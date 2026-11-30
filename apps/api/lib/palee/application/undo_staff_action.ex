defmodule Palee.Application.UndoStaffAction do
  @moduledoc """
  ADR-860: «Αναίρεση» and «Επανάληψη» for the person on the staff asking.

  0. Options: `expect_id` (the row the person means: the snackbar's, the
     menu's), `skip_finance` (pass over a money action on top) and
     `confirm_notice` (members heard of the action: send them a correction).
  1. The newest action may be a money action: undo is then refused with
     `{:finance_locked, entry}` so the screen explains why and what to do
     instead (ANR pick 12), unless the person chose to undo the one before
     (`skip_finance`); the money row is passed over only once that undo
     went through.
  2. A row other than `expect_id` on top: `{:not_on_top, state}`, nothing
     runs (another tab did or undid something meanwhile).
  3. The person must still hold one of the capabilities of the original
     route; the row is claimed atomically (another tab cannot run it twice)
     and its operation runs through `UndoOperations`, with offers switched
     off.
  4. The thing changed since: the row is discarded for good and the answer
     names who changed it last (`{:undo_conflict, info}`, pick 10). A refusal
     that will not change (no right any more, gone, invalid) also discards
     it (`{:undo_refused, info}`), so it never blocks the actions before it.
     A run that raises discards the row too (it may have changed part of
     it) and raises on.
  5. Done: the row moves on, the «Αρχείο ενεργειών» records the undo or redo
     with what it reached (in the area of the original action), and the new
     state comes back.
  """

  alias Palee.{ActivityLog, Identity, Undo}
  alias Palee.Application.{CheckInActions, UndoOperations}
  alias Palee.Organizations.Domain.TenantAuthorization

  require Logger

  @type direction :: :undo | :redo

  # Errors worth trying again later: the row goes back as it was.
  @transient [:timeout, :busy, :unavailable, :locked]

  @spec call(map(), direction(), map()) :: {:ok, map()} | {:error, term()}
  def call(context, direction, opts \\ %{})

  def call(%{organization_id: _, user_id: actor} = context, direction, opts)
      when is_binary(actor) and direction in [:undo, :redo] do
    now = DateTime.utc_now()
    state = Undo.state_rows(context, now)

    with {:ok, entry, passed_over} <- pick(state, direction, opts),
         :ok <- expected(context, entry, opts),
         :ok <- confirm_notice(entry, direction, opts, now),
         {:ok, claimed} <- claim(context, entry, direction),
         :ok <- allowed(context, claimed, direction) do
      context
      |> run(claimed, direction, Undo.notice_sent?(claimed, now))
      |> settle(context, claimed, direction, passed_over)
    end
  end

  def call(_context, _direction, _opts), do: {:error, :actor_required}

  # A money action on top: explain unless asked to reach the one before it.
  defp pick(%{finance: %{} = finance} = state, :undo, opts) do
    if opts[:skip_finance] == true,
      do: pick(%{state | finance: nil}, :undo, opts, finance),
      else: {:error, {:finance_locked, Undo.present(finance)}}
  end

  defp pick(state, direction, opts), do: pick(state, direction, opts, nil)

  defp pick(%{undo: nil}, :undo, _opts, _passed_over), do: {:error, :nothing_to_undo}
  defp pick(%{undo: entry}, :undo, _opts, passed_over), do: {:ok, entry, passed_over}
  defp pick(%{redo: nil}, :redo, _opts, _passed_over), do: {:error, :nothing_to_redo}
  defp pick(%{redo: entry}, :redo, _opts, passed_over), do: {:ok, entry, passed_over}

  defp expected(context, entry, opts) do
    case opts[:expect_id] do
      nil -> :ok
      id when id == entry.id -> :ok
      _other -> {:error, {:not_on_top, %{state: present_state(context)}}}
    end
  end

  # Members heard of the action already: the undo sends them a correction,
  # so the person confirms first (pick 6).
  defp confirm_notice(entry, :undo, opts, now) do
    if Undo.notice_sent?(entry, now) and opts[:confirm_notice] != true,
      do: {:error, {:notice_confirm_required, Undo.present(entry)}},
      else: :ok
  end

  defp confirm_notice(_entry, :redo, _opts, _now), do: :ok

  defp claim(context, entry, direction) do
    case Undo.claim(context, entry, direction) do
      nil -> {:error, if(direction == :undo, do: :nothing_to_undo, else: :nothing_to_redo)}
      claimed -> {:ok, claimed}
    end
  end

  # The route's capabilities, as the person holds them now: a right taken
  # away also takes away undoing what it allowed.
  defp allowed(context, entry, direction) do
    case Map.get(entry, :capabilities) || [] do
      [] ->
        :ok

      capabilities ->
        if Enum.any?(capabilities, &TenantAuthorization.can?(context, safe_atom(&1))),
          do: :ok,
          else: refuse(context, entry, direction, :forbidden)
    end
  end

  defp safe_atom(name) when is_binary(name) do
    String.to_existing_atom(name)
  rescue
    ArgumentError -> nil
  end

  defp run(context, entry, direction, notice_sent?) do
    case operation(entry, direction) do
      nil ->
        {:error, :not_redoable}

      {name, args} ->
        args = if notice_sent?, do: Map.put(args || %{}, "notice_sent", true), else: args || %{}

        try do
          Undo.replaying(fn -> UndoOperations.run(name, args, context) end)
        rescue
          error ->
            _discarded = Undo.discard(context, entry, direction)
            ActivityLog.note(%{skip: true})
            Logger.error("undo_run_failed #{Exception.format(:error, error, __STACKTRACE__)}")
            reraise error, __STACKTRACE__
        end
    end
  end

  defp operation(entry, :undo), do: {entry.undo_op, entry.undo_args}
  defp operation(%{redo_op: nil}, :redo), do: nil
  defp operation(entry, :redo), do: {entry.redo_op, entry.redo_args}

  defp settle({:ok, produced}, context, entry, direction, passed_over) do
    overrides = counterpart(entry, direction, produced)
    _finished = Undo.finish(context, entry, direction, overrides)
    _dismissed = passed_over && Undo.dismiss(context, passed_over)

    ActivityLog.note(%{
      subject_label: entry.label,
      subject: Map.drop(entry.subject || %{}, ["person_user_id"]),
      person_user_id: (entry.subject || %{})["person_user_id"],
      details: %{"action" => entry.action, "entry_id" => entry.id}
    })

    {:ok, %{state: present_state(context), done: Undo.present(entry)}}
  end

  defp settle({:error, :conflict}, context, entry, direction, passed_over),
    do: settle({:error, {:conflict, %{}}}, context, entry, direction, passed_over)

  # `details` say what stood in the way (e.g. the person a bulk change could
  # not take back), next to who changed it last.
  defp settle({:error, {:conflict, details}}, context, entry, direction, _passed_over)
       when is_map(details) do
    _discarded = Undo.discard(context, entry, direction)
    ActivityLog.note(%{skip: true})
    {:error, {:undo_conflict, Map.merge(conflict_info(context, entry), details)}}
  end

  defp settle({:error, reason}, context, entry, direction, _passed_over)
       when reason in @transient do
    _released = Undo.release(context, entry, direction)
    ActivityLog.note(%{skip: true})
    {:error, reason}
  end

  defp settle({:error, reason}, context, entry, direction, _passed_over),
    do: refuse(context, entry, direction, reason)

  # It will never run: out of the stack, with the reason in words the
  # screens know (forbidden, not_found, invalid).
  defp refuse(context, entry, direction, reason) do
    _discarded = Undo.discard(context, entry, direction)
    ActivityLog.note(%{skip: true})

    {:error,
     {:undo_refused,
      %{entry: Undo.present(entry), state: present_state(context), reason: refusal(reason)}}}
  end

  defp refusal(reason) when reason in [:forbidden, :unauthorized, :branch_forbidden],
    do: "forbidden"

  defp refusal(reason) when reason in [:not_found, :gone], do: "not_found"
  defp refusal(_reason), do: "invalid"

  # The new id of something re-created goes to the opposite operation.
  defp counterpart(entry, :undo, produced) when map_size(produced) > 0,
    do: %{redo_args: Map.merge(entry.redo_args || %{}, produced)}

  defp counterpart(entry, :redo, produced) when map_size(produced) > 0,
    do: %{undo_args: Map.merge(entry.undo_args || %{}, produced)}

  defp counterpart(_entry, _direction, _produced), do: %{}

  defp present_state(context) do
    {:ok, state} = Undo.state(context)
    Undo.present_state(state)
  end

  # Who changed the same thing after the action (from the activity log).
  defp conflict_info(context, entry) do
    base = %{entry: Undo.present(entry), state: present_state(context)}

    subject = Map.drop(entry.subject || %{}, ["person_user_id"])

    case ActivityLog.last_change_by_other(context, subject, entry.inserted_at) do
      %{actor_user_id: actor_id, action: action, occurred_at: at} ->
        Map.merge(base, %{
          by_name: name(actor_id),
          by_user_id: actor_id,
          by_action: action,
          at: at
        })

      nil ->
        base
    end
  end

  defp name(nil), do: nil

  defp name(user_id),
    do: [user_id] |> Identity.list_by_ids() |> List.first() |> CheckInActions.display_name()
end
