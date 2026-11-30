defmodule Palee.Undo do
  @moduledoc """
  ADR-860: undo and redo of the actions a person on the staff takes, for 1
  hour, their own only (ANR picks 7 and 9).

  * Offering. A use case that can be undone calls `offer/1` during the
    request with the operation that undoes it and the one that redoes it
    (names of `Palee.Application.UndoOperations`). `PaleeWeb.Plugs.OfferUndo`
    stores the offer after a 2xx (`record/2`) and tells the screens. While an
    undo or redo runs (`replaying/1`), offers are ignored.
  * Reading. `state/1` is what «Αναίρεση» and «Επανάληψη» reach now
    (`Domain.Stack`), and whether the newest action was a money action.
  * Running. `claim/3`, `finish/4`, `release/3`, `discard/3` move a row
    through its statuses atomically; `Palee.Application.UndoStaffAction`
    runs the operation between them.
  """

  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Undo.Domain.Stack

  require Logger

  @offer_key {__MODULE__, :offer}
  @replaying_key {__MODULE__, :replaying}

  @type op :: {String.t(), map()}
  @type offer :: %{
          required(:undo) => op(),
          optional(:redo) => op() | nil,
          optional(:label) => String.t() | nil,
          optional(:notice) => boolean(),
          optional(:action) => String.t(),
          optional(:subject) => map()
        }

  @hold_seconds 5

  defp store, do: Application.fetch_env!(:palee, :undo_store)

  @doc "How long notices to members wait, so a quick undo reaches nobody (ANR pick 6)."
  def hold_seconds, do: @hold_seconds

  @doc "Whether undoing the row now would reach members who already heard of it."
  def notice_sent?(%{notice: true, inserted_at: %DateTime{} = at}, %DateTime{} = now),
    do: DateTime.diff(now, at, :millisecond) >= @hold_seconds * 1_000

  def notice_sent?(_entry, _now), do: false

  # ── Offering ────────────────────────────────────────────────────────────

  @doc """
  Offers the current request's action for undo: `undo: {op, args}` takes it
  back, `redo: {op, args}` (optional) does it again; `label` names what it
  touched (a person, a space). `notice: true` when the action tells members
  (they must hear it only after `hold_seconds/0`, so an undo before that
  reaches nobody; an undo after it asks first and sends a correction).
  `action` names the activity key the offer belongs to (the route's key
  when left out) and `subject` adds ids that name what it touched, so a later
  change by someone else is found (`ActivityLog.last_change_by_other/3`).
  Ignored while an undo or redo runs. A second offer in the same request
  makes the request not undoable: it did two things, and one inverse would
  take back only one of them (`take_offer/0` answers `:ambiguous`).

  When undone after members heard of it, the undo operation's arguments
  carry `"notice_sent" => true`, so it sends them the correction.
  """
  @spec offer(offer()) :: :ok
  def offer(%{undo: {undo_op, undo_args}} = spec) when is_binary(undo_op) and is_map(undo_args) do
    cond do
      replaying?() ->
        :ok

      Process.get(@offer_key) != nil ->
        Process.put(@offer_key, :ambiguous)
        :ok

      true ->
        put_offer(spec, undo_op, undo_args)
    end
  end

  defp put_offer(spec, undo_op, undo_args) do
    Process.put(@offer_key, %{
      undo_op: undo_op,
      undo_args: stringify(undo_args),
      redo_op: redo_op(spec),
      redo_args: redo_args(spec),
      label: Map.get(spec, :label),
      action: Map.get(spec, :action),
      notice: Map.get(spec, :notice, false) == true,
      subject: stringify(Map.get(spec, :subject, %{}))
    })

    :ok
  end

  @doc "Takes (and clears) the current request's offer: a map, `:ambiguous` or nil."
  def take_offer, do: Process.delete(@offer_key)

  @doc "Clears an offer left by an earlier request of this process."
  def clear_offer, do: Process.delete(@offer_key) && :ok

  @doc "Runs `fun` as an undo or redo: use cases called inside offer nothing."
  def replaying(fun) when is_function(fun, 0) do
    previous = Process.put(@replaying_key, true)

    try do
      fun.()
    after
      if previous, do: Process.put(@replaying_key, previous), else: Process.delete(@replaying_key)
      Process.delete(@offer_key)
    end
  end

  def replaying?, do: Process.get(@replaying_key, false) == true

  # ── Recording ───────────────────────────────────────────────────────────

  @doc """
  Stores an action of `context.user_id`: `kind` "reversible" (with the
  offer's operations) or "finance". A newer action discards what could be
  redone, and rows that expired go.
  """
  def record(%{organization_id: _, user_id: actor} = context, attrs)
      when is_binary(actor) and is_map(attrs) do
    now = DateTime.utc_now()

    row =
      attrs
      |> Map.take([
        :action,
        :kind,
        :label,
        :notice,
        :subject,
        :capabilities,
        :undo_op,
        :undo_args,
        :redo_op,
        :redo_args
      ])
      |> Map.merge(%{actor_user_id: actor, changed_at: now, expires_at: Stack.expires_at(now)})

    RepoContext.run(context, fn -> store().record(actor, row, now) end)
  end

  def record(_context, _attrs), do: {:error, :actor_required}

  @doc "A newer action that cannot be undone still ends what could be redone."
  def discard_redos(%{organization_id: _, user_id: actor} = context) when is_binary(actor) do
    RepoContext.run(context, fn -> store().discard_redos(actor) end)
    :ok
  end

  def discard_redos(_context), do: :ok

  @doc """
  Deletes every row of the box (whoever's) whose subject holds `match`
  (string keys), e.g. `%{"lead_id" => id}` when a lead is erased: what the
  rows kept of it (a name, an email, a phone) goes with it. `{:ok, count}`;
  run it in the same transaction as the erasure.
  """
  def forget(%{organization_id: organization_id} = context, match)
      when is_binary(organization_id) and is_map(match) and map_size(match) > 0 do
    match = stringify(match)
    {:ok, RepoContext.run(context, fn -> store().forget(organization_id, match) end)}
  end

  # ── Reading ─────────────────────────────────────────────────────────────

  @doc "`%{undo, redo, finance}`: the rows each button reaches now, or nil."
  def state(%{organization_id: _, user_id: actor} = context) when is_binary(actor) do
    {:ok, state_rows(context, DateTime.utc_now())}
  end

  def state(_context), do: {:error, :actor_required}

  @doc "The same, for the use case that acts on it."
  def state_rows(%{user_id: actor} = context, now) do
    since = DateTime.add(now, -Stack.window_seconds(), :second)
    stale = DateTime.add(now, -Stack.stale_seconds(), :second)

    RepoContext.run(context, fn ->
      _stale = store().discard_stale(actor, stale)

      actor
      |> store().recent(since, Stack.max_entries())
      |> Stack.state(now)
    end)
  end

  @doc "What the screens see of a row."
  def present(nil), do: nil

  def present(entry) do
    %{
      id: entry.id,
      action: entry.action,
      kind: entry.kind,
      label: entry.label,
      notice: Map.get(entry, :notice, false),
      person_user_id: get_in(entry, [:subject, "person_user_id"]),
      at: entry.inserted_at
    }
  end

  def present_state(%{undo: undo, redo: redo, finance: finance}),
    do: %{undo: present(undo), redo: present(redo), finance: present(finance)}

  # ── Running ─────────────────────────────────────────────────────────────

  @doc "Claims a row for an undo or redo; nil when someone (another tab) got it first."
  def claim(%{user_id: actor} = context, entry, direction) when direction in [:undo, :redo] do
    if Stack.claimable?(entry, direction, DateTime.utc_now()) do
      transition(
        context,
        actor,
        entry,
        Stack.from_status(direction),
        Stack.running_status(direction),
        %{}
      )
    end
  end

  @doc "Marks a claimed row undone (or done again), with new arguments when the operation re-created something."
  def finish(%{user_id: actor} = context, entry, direction, overrides) when is_map(overrides) do
    transition(
      context,
      actor,
      entry,
      Stack.running_status(direction),
      Stack.finished_status(direction),
      Map.new(overrides, fn {key, value} -> {key, stringify(value)} end)
    )
  end

  @doc "Gives a claimed row back as it was (the operation failed, nothing changed)."
  def release(%{user_id: actor} = context, entry, direction),
    do:
      transition(
        context,
        actor,
        entry,
        Stack.running_status(direction),
        Stack.from_status(direction),
        %{}
      )

  @doc "Ends a claimed row for good (the thing changed since: it can never be undone)."
  def discard(%{user_id: actor} = context, entry, direction),
    do: transition(context, actor, entry, Stack.running_status(direction), "discarded", %{})

  @doc """
  Ends a row that was never claimed, or whose claim was taken back with its
  transaction: it can never run (refused, changed since, or its run raised).
  """
  def drop(%{user_id: actor} = context, entry, direction),
    do: transition(context, actor, entry, Stack.from_status(direction), "discarded", %{})

  @doc """
  ADR-860: runs `fun` (a claim, the operation and the row moving on) as one
  database transaction. Effects that leave the database wait for the commit
  and are dropped on a rollback (`Palee.AfterCommit`).
  """
  def atomically(fun) when is_function(fun, 0) do
    {result, effects} = Palee.AfterCommit.collect(fn -> store().atomically(fun) end)
    if match?({:ok, _value}, result), do: Palee.AfterCommit.flush(effects)
    result
  end

  @doc "Passes over a money action on top, so «Αναίρεση» reaches the one before it."
  def dismiss(%{user_id: actor} = context, %{kind: "finance"} = entry),
    do: transition(context, actor, entry, "done", "dismissed", %{})

  defp transition(context, actor, entry, from, to, changes) do
    RepoContext.run(context, fn -> store().transition(actor, entry.id, from, to, changes) end)
  end

  # ── Tenant data ─────────────────────────────────────────────────────────

  def tenant_data_policy, do: Palee.Undo.Domain.TenantDataPolicy.policy()

  def tenant_data_inventory(context),
    do: Palee.TenantData.TableStore.inventory(tenant_data_policy(), context)

  def export_tenant_data(context, mode \\ :full),
    do: Palee.TenantData.TableStore.export(tenant_data_policy(), context, mode)

  def purge_tenant_data(context),
    do: Palee.TenantData.TableStore.purge(tenant_data_policy(), context)

  # ── Helpers ─────────────────────────────────────────────────────────────

  defp redo_op(%{redo: {op, args}}) when is_binary(op) and is_map(args), do: op
  defp redo_op(_spec), do: nil

  defp redo_args(%{redo: {op, args}}) when is_binary(op) and is_map(args), do: stringify(args)
  defp redo_args(_spec), do: %{}

  # Arguments are stored as JSON: string keys, plain values.
  defp stringify(map) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {key, value} -> {to_string(key), stringify(value)} end)

  defp stringify(list) when is_list(list), do: Enum.map(list, &stringify/1)
  defp stringify(%DateTime{} = at), do: DateTime.to_iso8601(at)

  defp stringify(value) when is_atom(value) and value not in [nil, true, false],
    do: Atom.to_string(value)

  defp stringify(value), do: value
end
