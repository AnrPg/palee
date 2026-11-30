defmodule Palee.Undo.Domain.Stack do
  @moduledoc """
  ADR-860: what «Αναίρεση» and «Επανάληψη» reach for one person, from their
  own rows (pure).

  * Only the newest 20 actions of the last hour count (ANR pick 7).
  * «Αναίρεση» takes the newest `done` reversible action.
  * «Επανάληψη» takes the action undone most recently; a newer action
    discards it (the store marks those rows `discarded`), as everywhere.
  * When the newest action is a money action (`finance`), the screens show
    «🔒 Αναίρεση» and explain why (pick 12); passing over it dismisses it.
  """

  @window_seconds 3_600
  @stale_seconds 60
  @max_entries 20
  @kinds ~w(reversible finance)
  @statuses ~w(done undoing undone redoing discarded dismissed)

  @type entry :: %{
          required(:id) => String.t(),
          required(:kind) => String.t(),
          required(:status) => String.t(),
          required(:inserted_at) => DateTime.t(),
          required(:changed_at) => DateTime.t(),
          required(:expires_at) => DateTime.t(),
          optional(atom()) => term()
        }

  @type state :: %{undo: entry() | nil, redo: entry() | nil, finance: entry() | nil}

  def kinds, do: @kinds
  def statuses, do: @statuses
  def window_seconds, do: @window_seconds
  def max_entries, do: @max_entries

  @doc "A row still `undoing`/`redoing` after this long belongs to a run that died."
  def stale_seconds, do: @stale_seconds

  @doc "When an action done at `now` stops being undoable."
  @spec expires_at(DateTime.t()) :: DateTime.t()
  def expires_at(%DateTime{} = now), do: DateTime.add(now, @window_seconds, :second)

  @doc "The rows that still count, newest first: unexpired, at most 20."
  @spec live([entry()], DateTime.t()) :: [entry()]
  def live(entries, %DateTime{} = now) when is_list(entries) do
    entries
    |> Enum.reject(&expired?(&1, now))
    |> Enum.sort_by(&{&1.inserted_at, &1.id}, &newer_or_same?/2)
    |> Enum.take(@max_entries)
  end

  @doc "What undo, redo and the finance lock reach now."
  @spec state([entry()], DateTime.t()) :: state()
  def state(entries, %DateTime{} = now) do
    live = live(entries, now)

    %{
      undo: Enum.find(live, &(&1.kind == "reversible" and &1.status == "done")),
      redo: redo_candidate(live),
      finance: finance_on_top(live)
    }
  end

  @doc "Whether the row may still be claimed for an undo (true) or a redo."
  @spec claimable?(entry(), :undo | :redo, DateTime.t()) :: boolean()
  def claimable?(entry, :undo, now),
    do: entry.kind == "reversible" and entry.status == "done" and not expired?(entry, now)

  def claimable?(entry, :redo, now),
    do: entry.kind == "reversible" and entry.status == "undone" and not expired?(entry, now)

  @doc "The status a row moves to while an undo or redo runs, and after it."
  def running_status(:undo), do: "undoing"
  def running_status(:redo), do: "redoing"
  def finished_status(:undo), do: "undone"
  def finished_status(:redo), do: "done"
  def from_status(:undo), do: "done"
  def from_status(:redo), do: "undone"

  @spec expired?(entry(), DateTime.t()) :: boolean()
  def expired?(%{expires_at: %DateTime{} = expires_at}, now),
    do: DateTime.compare(expires_at, now) != :gt

  # The newest action is a money action nobody passed over yet.
  defp finance_on_top(live) do
    case Enum.find(live, &(&1.status in ["done", "undoing", "redoing"])) do
      %{kind: "finance"} = entry -> entry
      _other -> nil
    end
  end

  # The action undone last, unless something was done after it was undone
  # (e.g. in another tab while the undo still ran), and only with a redo.
  defp redo_candidate(live) do
    candidate =
      live
      |> Enum.filter(&(&1.kind == "reversible" and &1.status == "undone"))
      |> Enum.sort_by(&{&1.changed_at, &1.id}, &newer_or_same?/2)
      |> List.first()

    cond do
      is_nil(candidate) -> nil
      Map.has_key?(candidate, :redo_op) and is_nil(candidate.redo_op) -> nil
      Enum.any?(live, &done_after?(&1, candidate)) -> nil
      true -> candidate
    end
  end

  defp done_after?(%{id: id}, %{id: id}), do: false

  defp done_after?(entry, candidate),
    do:
      entry.status not in ["discarded", "dismissed"] and
        DateTime.compare(entry.inserted_at, candidate.changed_at) == :gt

  defp newer_or_same?({a_at, a_id}, {b_at, b_id}) do
    case DateTime.compare(a_at, b_at) do
      :gt -> true
      :lt -> false
      :eq -> a_id >= b_id
    end
  end
end
