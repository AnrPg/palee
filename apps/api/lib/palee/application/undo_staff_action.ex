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
  3. One database transaction (ANR, 2026-11-30): the row is claimed (another
     tab claiming it waits, then finds it gone), the person must still hold
     one of the capabilities of the original route, the operation runs
     through `UndoOperations` with offers switched off, and the row moves
     on. Whatever stops it takes back everything it wrote, also halfway
     through an operation of many steps, and effects that leave the
     database (realtime hints, domain events) wait for the commit
     (`Palee.AfterCommit`).
  4. The thing changed since: the row is discarded for good and the answer
     names who changed it last (`{:undo_conflict, info}`, pick 10). A refusal
     that will not change (no right any more, gone, invalid) also discards
     it (`{:undo_refused, info}`), so it never blocks the actions before it.
     A run that raises discards the row too and raises on; a transient
     error leaves it as it was.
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
         :ok <- confirm_notice(entry, direction, opts, now) do
      attempt(context, entry, direction, Undo.notice_sent?(entry, now), passed_over)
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

  # ADR-860: the claim, the operation and the row moving on are one
  # database transaction. Whatever stops it (a refusal, a conflict, a raise,
  # a failure halfway through an operation of many steps) takes back all it
  # wrote, and effects that leave the database (realtime hints, domain
  # events) are dropped with it. Another tab claiming the same row waits for
  # the transaction and then finds it gone.
  defp attempt(context, entry, direction, notice_sent?, passed_over) do
    context
    |> transaction(entry, direction, notice_sent?, passed_over)
    |> settle(context, entry, direction)
  rescue
    error ->
      case database_failure(error) do
        :transient ->
          ActivityLog.note(%{skip: true})
          {:error, :busy}

        :refused ->
          # A real bug (a bad column, a cast) also lands here: keep it seen.
          Logger.warning(
            "undo_database_refused #{database_code(error)} #{Exception.message(error)}"
          )

          refuse(context, entry, direction, :invalid)

        :other ->
          raised(context, entry, direction, error, __STACKTRACE__)
      end
  end

  # A database error during the run: everything was rolled back. A lock or
  # deadlock is worth trying again (the row stays); a constraint the undo
  # ran into (a name taken since) or an aborted statement is a refusal.
  @transient_codes [
    :lock_not_available,
    :deadlock_detected,
    :serialization_failure,
    :query_canceled
  ]

  defp database_failure(%Postgrex.Error{postgres: %{code: code}}) when code in @transient_codes,
    do: :transient

  defp database_failure(%Postgrex.Error{postgres: %{code: _code}}), do: :refused
  # An inner transaction of the operation rolled back (a store refusing):
  # the statements after it fail with "transaction rolling back".
  defp database_failure(%DBConnection.ConnectionError{message: message}) do
    if String.contains?(message, "rolling back"), do: :refused, else: :transient
  end

  defp database_failure(%DBConnection.TransactionError{}), do: :refused
  defp database_failure(%Ecto.ConstraintError{}), do: :refused
  defp database_failure(_error), do: :other

  defp database_code(%Postgrex.Error{postgres: %{code: code}}), do: "code=#{code}"
  defp database_code(_error), do: "code=none"

  defp raised(context, entry, direction, error, stacktrace) do
    _dropped = Undo.drop(context, entry, direction)
    ActivityLog.note(%{skip: true})
    Logger.error("undo_run_failed #{Exception.format(:error, error, stacktrace)}")
    reraise error, stacktrace
  end

  defp transaction(context, entry, direction, notice_sent?, passed_over) do
    Undo.atomically(fn ->
      with {:ok, claimed} <- claim(context, entry, direction),
           :ok <- allowed(context, claimed),
           {:ok, produced} <- run(context, claimed, direction, notice_sent?),
           {:ok, _finished} <- finish(context, claimed, direction, produced) do
        _dismissed = passed_over && Undo.dismiss(context, passed_over)
        {:ok, claimed}
      end
      |> expected_result()
    end)
  end

  # An operation answering anything but {:ok, map} or {:error, _} is a
  # refusal, never a crash of the engine.
  defp expected_result({:ok, _claimed} = ok), do: ok
  defp expected_result({:error, _reason} = error), do: error

  defp expected_result(other) do
    Logger.warning("undo_unexpected_result #{inspect(other, limit: 5)}")
    {:error, :invalid}
  end

  defp claim(context, entry, direction) do
    case Undo.claim(context, entry, direction) do
      nil -> {:error, {:engine, direction_nothing(direction)}}
      claimed -> {:ok, claimed}
    end
  end

  defp direction_nothing(:undo), do: :nothing_to_undo
  defp direction_nothing(:redo), do: :nothing_to_redo

  # The route's capabilities, as the person holds them now: a right taken
  # away also takes away undoing what it allowed.
  defp allowed(context, entry) do
    case Map.get(entry, :capabilities) || [] do
      [] ->
        :ok

      capabilities ->
        if Enum.any?(capabilities, &TenantAuthorization.can?(context, safe_atom(&1))),
          do: :ok,
          else: {:error, {:engine, :forbidden}}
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
        Undo.replaying(fn -> UndoOperations.run(name, args, context) end)
    end
  end

  defp operation(entry, :undo), do: {entry.undo_op, entry.undo_args}
  defp operation(%{redo_op: nil}, :redo), do: nil
  defp operation(entry, :redo), do: {entry.redo_op, entry.redo_args}

  defp finish(context, entry, direction, produced) do
    case Undo.finish(context, entry, direction, counterpart(entry, direction, produced)) do
      nil -> {:error, :busy}
      finished -> {:ok, finished}
    end
  end

  defp settle({:ok, claimed}, context, entry, _direction) do
    ActivityLog.note(%{
      subject_label: claimed.label,
      subject: Map.drop(claimed.subject || %{}, ["person_user_id"]),
      person_user_id: (claimed.subject || %{})["person_user_id"],
      details: %{"action" => claimed.action, "entry_id" => entry.id}
    })

    {:ok, %{state: present_state(context), done: Undo.present(claimed)}}
  end

  # Someone (another tab) got the row first: nothing ran.
  defp settle({:error, {:engine, nothing}}, _context, _entry, _direction)
       when nothing in [:nothing_to_undo, :nothing_to_redo] do
    ActivityLog.note(%{skip: true})
    {:error, nothing}
  end

  defp settle({:error, {:engine, :forbidden}}, context, entry, direction),
    do: refuse(context, entry, direction, :forbidden)

  defp settle({:error, :conflict}, context, entry, direction),
    do: settle({:error, {:conflict, %{}}}, context, entry, direction)

  # `details` say what stood in the way (e.g. the person a bulk change could
  # not take back), next to who changed it last.
  defp settle({:error, {:conflict, details}}, context, entry, direction) when is_map(details) do
    _dropped = Undo.drop(context, entry, direction)
    ActivityLog.note(%{skip: true})
    {:error, {:undo_conflict, Map.merge(conflict_info(context, entry), details)}}
  end

  # Worth trying again: everything was taken back, the row is as it was.
  defp settle({:error, reason}, _context, _entry, _direction) when reason in @transient do
    ActivityLog.note(%{skip: true})
    {:error, reason}
  end

  defp settle({:error, reason}, context, entry, direction),
    do: refuse(context, entry, direction, reason)

  # It will never run: out of the stack, with the reason in words the
  # screens know (forbidden, not_found, invalid).
  defp refuse(context, entry, direction, reason) do
    _dropped = Undo.drop(context, entry, direction)
    ActivityLog.note(%{skip: true})

    {:error,
     {:undo_refused,
      %{entry: Undo.present(entry), state: present_state(context), reason: refusal(reason)}}}
  end

  # Areas name their own reasons (`:space_not_found`, `:site_domain_not_found`,
  # `:branch_forbidden`); the screens know three.
  defp refusal(reason) when reason in [:forbidden, :unauthorized], do: "forbidden"
  defp refusal(reason) when reason in [:not_found, :gone], do: "not_found"

  defp refusal(reason) when is_atom(reason) do
    name = Atom.to_string(reason)

    cond do
      String.ends_with?(name, "_not_found") or String.ends_with?(name, "_gone") ->
        "not_found"

      String.ends_with?(name, "_forbidden") or String.ends_with?(name, "_unauthorized") ->
        "forbidden"

      true ->
        "invalid"
    end
  end

  defp refusal({reason, _detail}) when is_atom(reason), do: refusal(reason)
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
