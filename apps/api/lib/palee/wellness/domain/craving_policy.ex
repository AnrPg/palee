defmodule Palee.Wellness.Domain.CravingPolicy do
  @moduledoc """
  Λιγούρα (ADR-159 §3, vision §7.7, mockup 22): intensity 1–10, what caused it,
  what happened, and «Χρειάζομαι στήριξη». People log a craving while it is
  happening, so the outcome may come later: a craving saved as still ongoing
  gets one gentle «Πώς πήγε;» after `follow_up_minutes/0`.

  ADR-970: how it went is a timeline of updates, not one overwritten field.
  An «Ακόμα την έχω» update asks «Πώς πήγε;» once more, never more than
  `follow_ups_max/0` times in all. The history lists cravings newest first,
  filtered by `history_filters/0`, with a short summary of a period.
  """

  @triggers ~w(stress fatigue boredom social hunger other)
  @outcomes ~w(ongoing resisted ate_off_plan)
  @history_filters ~w(all open resisted ate_off_plan)
  @follow_up_minutes 20
  @follow_ups_max 2
  @updates_max 50
  @note_max 500
  @history_page 30
  @history_page_max 100

  def triggers, do: @triggers
  def outcomes, do: @outcomes
  def history_filters, do: @history_filters
  def follow_up_minutes, do: @follow_up_minutes
  def follow_ups_max, do: @follow_ups_max
  def updates_max, do: @updates_max
  def note_max, do: @note_max
  def intensity_range, do: 1..10

  @doc "When to ask «Πώς πήγε;» for a craving with `outcome`, saved at `now`."
  def follow_up_at(outcome, %DateTime{} = now) when outcome in [nil, "ongoing"],
    do: DateTime.add(now, @follow_up_minutes * 60, :second)

  def follow_up_at(_outcome, _now), do: nil

  @doc "Distinct, known causes in catalogue order."
  def normalize_triggers(triggers) when is_list(triggers) do
    triggers = Enum.map(triggers, &to_string/1)

    if Enum.all?(triggers, &(&1 in @triggers)),
      do: {:ok, Enum.filter(@triggers, &(&1 in triggers))},
      else: {:error, :invalid_craving_trigger}
  end

  def normalize_triggers(nil), do: {:ok, []}
  def normalize_triggers(_triggers), do: {:error, :invalid_craving_trigger}

  @doc "Whether the craving is still open: «Ακόμα την έχω» or no answer yet."
  def open?(%{outcome: outcome}), do: outcome in [nil, "ongoing"]

  @doc """
  The member's «Δώσε ενημέρωση» (ADR-970). Answers `{:ok, changes, updates}`:
  the outcome and follow-up fields to store, and the timeline with the new
  update last. `note` is the optional line of this update, not the craving's.
  """
  def give_update(craving, outcome, note, %DateTime{} = now) do
    updates = craving.updates || []

    cond do
      outcome not in @outcomes ->
        {:error, :invalid_craving_outcome}

      length(updates) >= @updates_max ->
        {:error, :craving_updates_full}

      too_long?(note) ->
        {:error, :craving_note_too_long}

      true ->
        update = %{id: Ecto.UUID.generate(), at: now, outcome: outcome, note: blank(note)}

        changes =
          Map.merge(
            %{outcome: outcome, outcome_at: outcome_at(craving, outcome, now)},
            follow_up(craving, outcome, now)
          )

        {:ok, changes, Enum.map(updates, &as_map/1) ++ [update]}
    end
  end

  @doc """
  The follow-up fields after the outcome becomes `outcome` at `now`. A settled
  craving cancels a pending «Πώς πήγε;». An open one keeps a pending one, and
  when the last one already went out, asks again while fewer than
  `follow_ups_max/0` went out in all.
  """
  def follow_up(craving, outcome, now) when outcome in [nil, "ongoing"] do
    pending? = not is_nil(craving.follow_up_at) and is_nil(craving.followed_up_at)

    cond do
      pending? -> %{}
      (craving.follow_ups_sent || 0) < @follow_ups_max -> rearm(outcome, now)
      true -> %{}
    end
  end

  def follow_up(_craving, _outcome, _now), do: %{follow_up_at: nil}

  defp rearm(outcome, now), do: %{follow_up_at: follow_up_at(outcome, now), followed_up_at: nil}

  @doc "Sets the note of the update `update_id`; a blank note removes it."
  def annotate_update(craving, update_id, note) do
    updates = Enum.map(craving.updates || [], &as_map/1)

    case {Enum.find_index(updates, &(&1.id == update_id)), too_long?(note)} do
      {nil, _too_long} -> {:error, :not_found}
      {_index, true} -> {:error, :craving_note_too_long}
      {index, false} -> {:ok, List.update_at(updates, index, &Map.put(&1, :note, blank(note)))}
    end
  end

  @doc "Page size of the history: the default, capped."
  def history_limit(nil), do: @history_page
  def history_limit(limit) when is_integer(limit) and limit > 0, do: min(limit, @history_page_max)

  def history_limit(limit) when is_binary(limit) do
    case Integer.parse(limit) do
      {value, ""} when value > 0 -> history_limit(value)
      _other -> {:error, :invalid_craving_page_size}
    end
  end

  def history_limit(_limit), do: {:error, :invalid_craving_page_size}

  @doc "A history filter from the request; nothing means every craving."
  def history_filter(nil), do: {:ok, "all"}
  def history_filter(""), do: {:ok, "all"}
  def history_filter(filter) when filter in @history_filters, do: {:ok, filter}
  def history_filter(_filter), do: {:error, :invalid_craving_filter}

  @doc """
  The history's summary line of `cravings`: how many, how they went, and the
  most frequent cause (ties go to catalogue order; nil without any cause).
  """
  def summary(cravings) do
    counts = Enum.frequencies_by(cravings, &(&1.outcome || "ongoing"))
    causes = cravings |> Enum.flat_map(& &1.triggers) |> Enum.frequencies()

    top =
      @triggers
      |> Enum.filter(&Map.has_key?(causes, &1))
      |> Enum.max_by(&Map.fetch!(causes, &1), fn -> nil end)

    %{
      count: length(cravings),
      resisted: Map.get(counts, "resisted", 0),
      ate_off_plan: Map.get(counts, "ate_off_plan", 0),
      open: Map.get(counts, "ongoing", 0),
      top_trigger: top
    }
  end

  defp outcome_at(%{outcome: outcome, outcome_at: %DateTime{} = at}, outcome, _now), do: at
  defp outcome_at(_craving, _outcome, now), do: now

  defp as_map(%{id: id, at: at, outcome: outcome} = update),
    do: %{id: id, at: at, outcome: outcome, note: Map.get(update, :note)}

  defp too_long?(note) when is_binary(note), do: String.length(String.trim(note)) > @note_max
  defp too_long?(_note), do: false

  defp blank(nil), do: nil

  defp blank(note) when is_binary(note) do
    case String.trim(note) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank(_note), do: nil
end
