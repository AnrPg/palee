defmodule Palee.Interests do
  @moduledoc """
  What a person does (ADR-183, ADR-950): the disciplines they train, a level
  for each, and «Άλλο» names the list does not have. Asked once by the
  first-run and editable in Εγώ › Ρυθμίσεις. Personal account data, never a
  gym's: only its owner reads or writes it. Γύρω μου and Partners read it to
  suggest, never to filter on their own.
  """

  alias Palee.Interests.Domain.InterestsPolicy
  alias Palee.Interests.InterestsStore

  defdelegate levels, to: InterestsPolicy
  defdelegate max_others, to: InterestsPolicy
  defdelegate normalize(params, opts), to: InterestsPolicy
  defdelegate resolve_others(interests, targets), to: InterestsPolicy
  defdelegate new_others(previous, next), to: InterestsPolicy

  @doc "The person's interests; an empty set when they never said."
  def get(context), do: InterestsStore.get(context) || InterestsPolicy.empty()

  @doc "Replaces the person's interests with already normalized `attrs`."
  defdelegate put(context, attrs, now), to: InterestsStore

  @doc "Every person's «Άλλο» named `folded` becomes discipline `target`."
  defdelegate adopt_others(folded, target), to: InterestsStore

  @doc "Discipline keys, most done and offered first."
  defdelegate popular(limit), to: InterestsStore
end
