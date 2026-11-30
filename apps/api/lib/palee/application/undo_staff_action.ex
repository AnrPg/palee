defmodule Palee.Application.UndoStaffAction do
  @moduledoc """
  ADR-860: «Αναίρεση» and «Επανάληψη» for the person on the staff asking.

  0. Options: `skip_finance` (pass over a money action on top) and
     `confirm_notice` (members heard of the action: send them a correction).
  1. The newest action may be a money action: undo is then refused with
     `{:finance_locked, entry}` so the screen explains why and what to do
     instead (ANR pick 12), unless the person chose to undo the one before
     (`skip_finance`), which passes over it.
  2. The row is claimed atomically (another tab cannot run it twice) and
     its operation runs through `UndoOperations`, with offers switched off.
  3. The thing changed since: the row is discarded for good and the answer
     names who changed it last (`{:undo_conflict, info}`, pick 10).
  4. Done: the row moves on, the «Αρχείο ενεργειών» records the undo or redo
     with what it reached, and the new state comes back.
  """

  alias Palee.{ActivityLog, Identity, Undo}
  alias Palee.Application.{CheckInActions, UndoOperations}

  @type direction :: :undo | :redo

  @spec call(map(), direction(), map()) :: {:ok, map()} | {:error, term()}
  def call(context, direction, opts \\ %{})

  def call(%{organization_id: _, user_id: actor} = context, direction, opts)
      when is_binary(actor) and direction in [:undo, :redo] do
    now = DateTime.utc_now()
    state = Undo.state_rows(context, now)

    with {:ok, entry} <- pick(context, state, direction, opts),
         :ok <- confirm_notice(entry, direction, opts, now),
         {:ok, claimed} <- claim(context, entry, direction) do
      context
      |> run(claimed, direction)
      |> settle(context, claimed, direction)
    end
  end

  def call(_context, _direction, _opts), do: {:error, :actor_required}

  # A money action on top: explain unless asked to reach the one before it.
  defp pick(_context, %{finance: %{} = finance}, :undo, opts)
       when not is_map_key(opts, :skip_finance),
       do: {:error, {:finance_locked, Undo.present(finance)}}

  defp pick(context, %{finance: %{} = finance} = state, :undo, %{skip_finance: true} = opts) do
    _dismissed = Undo.dismiss(context, finance)
    pick(context, %{state | finance: nil}, :undo, Map.delete(opts, :skip_finance))
  end

  defp pick(context, %{finance: %{}} = state, :undo, %{skip_finance: false} = opts),
    do: pick(context, %{state | finance: nil}, :undo, Map.delete(opts, :skip_finance))

  defp pick(_context, %{undo: nil}, :undo, _opts), do: {:error, :nothing_to_undo}
  defp pick(_context, %{undo: entry}, :undo, _opts), do: {:ok, entry}
  defp pick(_context, %{redo: nil}, :redo, _opts), do: {:error, :nothing_to_redo}
  defp pick(_context, %{redo: entry}, :redo, _opts), do: {:ok, entry}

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

  defp run(context, entry, :undo),
    do: Undo.replaying(fn -> UndoOperations.run(entry.undo_op, entry.undo_args, context) end)

  defp run(_context, %{redo_op: nil}, :redo), do: {:error, :not_redoable}

  defp run(context, entry, :redo),
    do: Undo.replaying(fn -> UndoOperations.run(entry.redo_op, entry.redo_args, context) end)

  defp settle({:ok, produced}, context, entry, direction) do
    overrides = counterpart(entry, direction, produced)
    _finished = Undo.finish(context, entry, direction, overrides)

    ActivityLog.note(%{
      subject_label: entry.label,
      details: %{"action" => entry.action, "entry_id" => entry.id}
    })

    {:ok, %{state: present_state(context), done: Undo.present(entry)}}
  end

  defp settle({:error, :conflict}, context, entry, direction) do
    _discarded = Undo.discard(context, entry, direction)
    ActivityLog.note(%{skip: true})
    {:error, {:undo_conflict, conflict_info(context, entry)}}
  end

  defp settle({:error, reason}, context, entry, direction) do
    _released = Undo.release(context, entry, direction)
    ActivityLog.note(%{skip: true})
    {:error, reason}
  end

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
