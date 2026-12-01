defmodule Palee.Workouts.Domain.WodArchiveItem do
  @moduledoc """
  ADR-920: the items of a person's «Αρχείο WOD» and their keys.

    * `class:<class id>:<WOD id>` - one WOD of a class they held a place in.
    * `assigned:<assignment id>` - a WOD their coach put in their programme.
    * `done:<workout identity>` - a workout they did that came from neither
      (freeform, a device, an earlier provider): the Vault's group of
      attempts (ADR-162), so the archive holds everything (ANR pick 1A).

  A key names an item for the person's own folders and hidden list, so it
  never changes while the item exists.

  ANR pick 12B: once a class with several WODs is over, the archive keeps
  the WOD the person did (their choice or their own version); with none of
  those, all of the class's WODs.
  """

  @uuid "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
  @key ~r/\A(class:#{@uuid}:#{@uuid}|assigned:#{@uuid})\z/
  @done ~r/\Adone:[^\p{Cc}]{1,190}\z/u

  def class_key(class_id, workout_id), do: "class:#{class_id}:#{workout_id}"
  def assigned_key(assignment_id), do: "assigned:#{assignment_id}"

  @doc "Whether a string is a well-formed item key."
  def valid_key?("done:" <> _identity = key), do: Regex.match?(@done, key)
  def valid_key?(key) when is_binary(key), do: Regex.match?(@key, String.downcase(key))
  def valid_key?(_key), do: false

  @doc "Keys from a request: each well-formed, at most `limit`, or :error."
  def parse_keys(keys, limit \\ 500)

  def parse_keys(keys, limit) when is_list(keys) do
    keys = keys |> Enum.map(&normalize/1) |> Enum.uniq()

    if keys != [] and length(keys) <= limit and Enum.all?(keys, &valid_key?/1),
      do: {:ok, keys},
      else: :error
  end

  def parse_keys(_keys, _limit), do: :error

  @doc """
  The WODs of a class the archive keeps (pick 12B): `workout_ids` is the
  class's WODs in order, `own_ids` the person's own versions of it,
  `chosen_id` the WOD they chose and `over?` whether the class has ended.
  """
  def class_workouts(workout_ids, own_ids, chosen_id, over?) do
    done = Enum.reject([chosen_id | own_ids], &is_nil/1)

    if over? and done != [],
      do: Enum.uniq(done),
      else: Enum.uniq(workout_ids ++ own_ids)
  end

  @doc "Whether a class has ended at `now`."
  def over?(%{scheduled_at: at} = class, %DateTime{} = now) do
    ends = DateTime.add(at, (Map.get(class, :duration_minutes) || 60) * 60, :second)
    DateTime.compare(ends, now) != :gt
  end

  defp normalize("done:" <> _identity = key), do: key
  defp normalize(key) when is_binary(key), do: key |> String.trim() |> String.downcase()
  defp normalize(key), do: key
end
