defmodule Palee.Mentions.Domain.Policy do
  @moduledoc """
  Who may tag whom, and who hears about it (ADR-1040 §2.2, §2.5, §2.6).

  Pure: the application gathers the facts (`admitting`: the people who admit
  a tag from the author, i.e. not blocked either way and their «Ποιος μπορεί
  να με κάνει tag» lets the author through, answered by the database without
  reading anyone's settings out; the author's rights in the context; the
  Palee team's limits) and this module decides.

  Only tokens new to the text are checked: a tag that was allowed when it was
  written stays when the text is edited later.
  """

  alias Palee.Mentions.Domain.Source

  @mention_policies ~w(everyone following nobody)
  @all_quiet_hours 6

  @type facts :: %{
          required(:source_kind) => String.t(),
          required(:author_id) => Ecto.UUID.t(),
          required(:limit) => pos_integer(),
          optional(:admitting) => MapSet.t(),
          optional(:known) => MapSet.t(),
          optional(:may_all?) => boolean(),
          optional(:classes) => MapSet.t(),
          optional(:all_today) => non_neg_integer(),
          optional(:all_daily_limit) => pos_integer()
        }

  @type error ::
          :too_many_mentions
          | :mention_not_allowed
          | :mention_target_not_found
          | :mention_special_not_allowed
          | :mention_all_not_allowed
          | :mention_all_daily_limit

  def mention_policies, do: @mention_policies
  def default_mention_policy, do: "everyone"
  def all_quiet_hours, do: @all_quiet_hours

  @doc """
  Checks the tokens of a text against the facts. `added` are the tokens new
  to the text (all of them for a new text); `all` every token in it.
  """
  @spec check([map()], [map()], facts()) :: :ok | {:error, error()}
  def check(all, added, facts) do
    with :ok <- check_limit(all, facts),
         :ok <- check_one_all(all) do
      Enum.reduce_while(added, :ok, fn token, :ok ->
        case check_token(token, facts) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  defp check_limit(all, %{limit: limit}) when length(all) > limit,
    do: {:error, :too_many_mentions}

  defp check_limit(_all, _facts), do: :ok

  defp check_one_all(all) do
    if Enum.count(all, &(&1.special == "all")) > 1,
      do: {:error, :too_many_mentions},
      else: :ok
  end

  defp check_token(%{kind: :special, special: special} = token, facts) do
    cond do
      not Source.special_allowed?(facts.source_kind, special) ->
        {:error, :mention_special_not_allowed}

      special == "all" and not Map.get(facts, :may_all?, false) ->
        {:error, :mention_all_not_allowed}

      special == "class" and not class_allowed?(token, facts) ->
        {:error, :mention_special_not_allowed}

      special == "all" and
          Map.get(facts, :all_today, 0) >= Map.get(facts, :all_daily_limit, 3) ->
        {:error, :mention_all_daily_limit}

      true ->
        :ok
    end
  end

  defp check_token(%{kind: :organization, id: id}, facts) do
    if known?(id, facts), do: :ok, else: {:error, :mention_target_not_found}
  end

  defp check_token(%{kind: :user, id: id}, facts) do
    cond do
      id == facts.author_id -> :ok
      not known?(id, facts) -> {:error, :mention_target_not_found}
      not may_tag?(id, facts) -> {:error, :mention_not_allowed}
      true -> :ok
    end
  end

  # `@class` only for a class the author may speak to: one they hold a place
  # in, or any class of the box when they are its staff.
  defp class_allowed?(%{class_id: class_id}, facts),
    do: facts |> Map.get(:classes, MapSet.new()) |> MapSet.member?(class_id)

  defp known?(id, facts), do: facts |> Map.get(:known, MapSet.new()) |> MapSet.member?(id)

  @doc "Whether `facts.author_id` may tag the person `id` (they are in `admitting`)."
  @spec may_tag?(Ecto.UUID.t(), facts()) :: boolean()
  def may_tag?(id, facts),
    do: facts |> Map.get(:admitting, MapSet.new()) |> MapSet.member?(id)

  @doc """
  Of the people a mention reaches (the person tagged, or everyone a group tag
  stands for), those who are told: never the author, never someone blocked
  either way, never someone whose setting refuses the author.
  """
  @spec recipients([Ecto.UUID.t()], facts()) :: [Ecto.UUID.t()]
  def recipients(user_ids, facts) do
    user_ids
    |> Enum.uniq()
    |> Enum.reject(&(&1 == facts.author_id))
    |> Enum.filter(&may_tag?(&1, facts))
  end

  @doc """
  Whether an `@all` sends a push: not when the same person sent one in the
  last #{@all_quiet_hours} hours (the card still appears).
  """
  @spec push_for_all?(DateTime.t() | nil, DateTime.t()) :: boolean()
  def push_for_all?(nil, _now), do: true

  def push_for_all?(%DateTime{} = last_all_at, %DateTime{} = now),
    do: DateTime.diff(now, last_all_at, :second) >= @all_quiet_hours * 3600

  @doc "Whether a person got more tag notifications this hour than the Palee team allows."
  @spec over_hourly_limit?(non_neg_integer(), pos_integer()) :: boolean()
  def over_hourly_limit?(count_this_hour, limit), do: count_this_hour >= limit

  @doc "Whether `value` is a valid «Ποιος μπορεί να με κάνει tag» choice."
  @spec valid_mention_policy?(term()) :: boolean()
  def valid_mention_policy?(value), do: value in @mention_policies
end
