defmodule Palee.Application.Undo.Workouts.Goals do
  @moduledoc """
  ADR-860: undo of what members aim for: a rank ladder made or archived
  (a new ladder is taken back by archiving it; promotions stay in people's
  history either way) and a seasonal challenge edited (the values before
  come back, if nobody changed them since).
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [allowed: 2, offer: 3, offer: 4]

  alias Palee.Application.{RankLadders, RankStanding, UpdateSeasonalChallenge}
  alias Palee.{Gamification, Ranks}

  @challenge_fields ~w(title description criteria_type criteria_value badge_key badge_label
                       starts_at ends_at)

  @impl true
  def reversible_keys do
    %{
      "rank_ladder.create" => ~w(rank_ladder.archive rank_ladder.restore),
      "rank_ladder.delete" => ~w(rank_ladder.restore rank_ladder.archive),
      "challenge.update" => ~w(challenge.update)
    }
  end

  # ── Offers (from the routes' controller actions) ──────────────────────────

  @doc "The ladder as it is now (`nil` when unknown), before a change."
  def ladder(context, id), do: Ranks.with_context(context, fn -> Ranks.get_ladder(id) end)

  @doc "A new ladder: taken back only while it reads as made and nobody holds a rank of it."
  def offer_ladder_created(context, %{id: id, name: name}) do
    with %{} = ladder <- ladder(context, id) do
      offer(
        {"rank_ladder.archive", %{id: id, fingerprint: fingerprint(ladder)}},
        {"rank_ladder.restore", %{id: id}},
        name,
        %{id: id}
      )
    end

    :ok
  end

  def offer_ladder_archived(%{id: id, name: name}),
    do: offer({"rank_ladder.restore", %{id: id}}, {"rank_ladder.archive", %{id: id}}, name)

  @doc "The challenge as it is now (`nil` when unknown), before a change."
  def challenge(context, id),
    do: Gamification.with_tenant_context(context, fn -> Gamification.get_challenge(id) end)

  def offer_challenge_updated(before, %{id: id} = challenge) do
    was = values(before)
    is = values(challenge)

    unless was == is do
      offer(
        {"challenge.update", %{id: id, fields: was, expect: is}},
        {"challenge.update", %{id: id, fields: is, expect: was}},
        challenge.title
      )
    end

    :ok
  end

  # ── Operations ────────────────────────────────────────────────────────────

  @impl true
  # Archived by someone else meanwhile, edited, or in use since it was
  # made: a conflict.
  def run("rank_ladder.archive", %{"id" => id} = args, context) do
    with :ok <- RankLadders.authorize(context),
         %{} = ladder <- ladder(context, id) || {:error, :conflict},
         :ok <- expect(unchanged?(context, ladder, args["fingerprint"])) do
      case RankLadders.archive(context, id) do
        :ok -> {:ok, %{}}
        {:error, :not_found} -> {:error, :conflict}
        error -> error
      end
    end
  end

  # Brought back by someone else since (or gone): a conflict.
  def run("rank_ladder.restore", %{"id" => id}, context) do
    case RankLadders.restore(context, id) do
      :ok -> {:ok, %{}}
      {:error, :not_found} -> {:error, :conflict}
      error -> error
    end
  end

  def run("challenge.update", %{"id" => id, "fields" => fields, "expect" => expected}, context) do
    with :ok <- allowed(context, [:manage_challenges]),
         %{} = now <- challenge(context, id) || {:error, :not_found},
         :ok <- expect(values(now) == expected),
         {:ok, _challenge} <-
           UpdateSeasonalChallenge.call(context, id, Map.take(fields, @challenge_fields)),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp unchanged?(_context, _ladder, nil), do: true

  defp unchanged?(context, ladder, fingerprint) do
    fingerprint(ladder) == fingerprint and
      not Ranks.with_context(context, fn -> Ranks.ladder_in_use?(ladder.id) end)
  end

  # The ladder with its ranks and skills, as the screens show it.
  defp fingerprint(ladder) do
    ladder
    |> RankStanding.present_ladder()
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  # What the journal keeps: plain JSON values (dates as ISO strings).
  defp values(challenge) do
    challenge
    |> Map.new(fn {key, value} -> {to_string(key), value} end)
    |> Map.take(@challenge_fields)
    |> Jason.encode!()
    |> Jason.decode!()
  end
end
