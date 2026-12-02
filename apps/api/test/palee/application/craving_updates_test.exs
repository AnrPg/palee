defmodule Palee.Application.CravingUpdatesTest do
  @moduledoc """
  ADR-970 under real Row Level Security: «Δώσε ενημέρωση» builds the
  craving's timeline, «Ακόμα την έχω» asks «Πώς πήγε;» once more and never
  a third time, and «Ιστορικό λιγούρας» pages the member's own cravings
  with a summary. Nobody else reads or updates them.
  """

  use Palee.DataCase, async: false

  @moduletag :rls_enforced

  import Palee.TestFixtures
  import Ecto.Query

  alias Palee.Application.{
    ChangeCraving,
    GetCravingHistory,
    GiveCravingUpdate,
    LogCraving,
    MyBody,
    WellnessNudges
  }

  alias Palee.Identity.UserContext
  alias Palee.Notifications.Notification
  alias Palee.Repo

  @now ~U[2026-10-20 10:00:00.000000Z]

  setup do
    member = user_fixture()
    other = user_fixture()
    member_ctx = UserContext.new(member)
    {:ok, _consents} = MyBody.grant(member_ctx, "health_data", ~U[2026-10-01 00:00:00.000000Z])
    %{member: member, member_ctx: member_ctx, other_ctx: UserContext.new(other)}
  end

  test "updates build a timeline; a note can follow; others cannot touch it", ctx do
    {:ok, craving} = LogCraving.call(ctx.member_ctx, %{"intensity" => 7}, @now)
    assert craving.updates == []

    later = DateTime.add(@now, 25, :minute)

    {:ok, ongoing} =
      GiveCravingUpdate.call(ctx.member_ctx, craving.id, %{"outcome" => "ongoing"}, later)

    assert [%{outcome: "ongoing", note: nil}] = ongoing.updates

    {:ok, settled} =
      GiveCravingUpdate.call(
        ctx.member_ctx,
        craving.id,
        %{"outcome" => "resisted", "note" => "  a tea  "},
        DateTime.add(later, 10, :minute)
      )

    assert %{outcome: "resisted", follow_up_at: nil} = settled

    assert [%{outcome: "ongoing"}, %{outcome: "resisted", note: "a tea", id: last_id}] =
             settled.updates

    {:ok, noted} =
      GiveCravingUpdate.annotate(ctx.member_ctx, craving.id, last_id, %{"note" => "green tea"})

    assert [_first, %{id: ^last_id, note: "green tea"}] = noted.updates

    assert {:error, :not_found} =
             GiveCravingUpdate.annotate(ctx.member_ctx, craving.id, Ecto.UUID.generate(), %{
               "note" => "x"
             })

    assert {:error, :invalid_craving_outcome} =
             GiveCravingUpdate.call(ctx.member_ctx, craving.id, %{"outcome" => "maybe"})

    assert {:error, :craving_note_too_long} =
             GiveCravingUpdate.call(ctx.member_ctx, craving.id, %{
               "outcome" => "resisted",
               "note" => String.duplicate("a", 501)
             })

    {:ok, _consents} =
      MyBody.grant(ctx.other_ctx, "health_data", ~U[2026-10-01 00:00:00.000000Z])

    assert {:error, :not_found} =
             GiveCravingUpdate.call(ctx.other_ctx, craving.id, %{"outcome" => "resisted"})

    assert {:error, :not_found} = GetCravingHistory.get(ctx.other_ctx, craving.id)
    assert {:ok, %{updates: [_, _]}} = GetCravingHistory.get(ctx.member_ctx, craving.id)
  end

  test "a correction that changes the outcome joins the timeline; one that does not keeps it",
       ctx do
    {:ok, craving} = LogCraving.call(ctx.member_ctx, %{"intensity" => 5}, @now)

    {:ok, corrected} = ChangeCraving.update(ctx.member_ctx, craving.id, %{"intensity" => 6}, @now)
    assert corrected.updates == []
    assert corrected.follow_up_at == craving.follow_up_at

    {:ok, settled} =
      ChangeCraving.update(ctx.member_ctx, craving.id, %{"outcome" => "ate_off_plan"}, @now)

    assert [%{outcome: "ate_off_plan"}] = settled.updates
    assert settled.follow_up_at == nil
  end

  test "«Ακόμα την έχω» asks once more after the first «Πώς πήγε;», never a third time", ctx do
    {:ok, craving} = LogCraving.call(ctx.member_ctx, %{"intensity" => 8}, @now)

    first = DateTime.add(@now, 21, :minute)
    assert :ok = WellnessNudges.call(first)
    assert notified(ctx.member) == 1

    # Still having it: asked again 20 minutes after this answer.
    {:ok, rearmed} =
      GiveCravingUpdate.call(ctx.member_ctx, craving.id, %{"outcome" => "ongoing"}, first)

    assert rearmed.followed_up_at == nil
    assert DateTime.diff(rearmed.follow_up_at, first, :minute) == 20

    second = DateTime.add(first, 21, :minute)
    assert :ok = WellnessNudges.call(second)
    assert notified(ctx.member) == 2

    # A third «Ακόμα την έχω» stays silent.
    {:ok, quiet} =
      GiveCravingUpdate.call(ctx.member_ctx, craving.id, %{"outcome" => "ongoing"}, second)

    assert quiet.follow_ups_sent == 2
    assert quiet.followed_up_at

    assert :ok = WellnessNudges.call(DateTime.add(second, 1, :hour))
    assert notified(ctx.member) == 2
  end

  test "the history pages newest first, filters, and sums up the period", ctx do
    for {minutes, intensity, outcome, triggers} <- [
          {0, 3, "resisted", ["stress"]},
          {10, 4, "ate_off_plan", ["stress", "boredom"]},
          {20, 5, nil, ["boredom"]},
          {30, 6, "resisted", ["stress"]}
        ] do
      params =
        %{"intensity" => intensity, "triggers" => triggers}
        |> then(&if(outcome, do: Map.put(&1, "outcome", outcome), else: &1))

      {:ok, _craving} =
        LogCraving.call(ctx.member_ctx, params, DateTime.add(@now, minutes, :minute))
    end

    assert {:ok, %{cravings: [%{intensity: 6}, %{intensity: 5}], next_cursor: cursor} = first} =
             GetCravingHistory.call(ctx.member_ctx, %{
               "limit" => "2",
               "summary_from" => "2026-09-21",
               "summary_to" => "2026-10-20"
             })

    assert first.summary == %{
             from: ~D[2026-09-21],
             to: ~D[2026-10-20],
             count: 4,
             resisted: 2,
             ate_off_plan: 1,
             open: 1,
             top_trigger: "stress"
           }

    assert {:ok, %{cravings: [%{intensity: 4}, %{intensity: 3}], next_cursor: nil, summary: nil}} =
             GetCravingHistory.call(ctx.member_ctx, %{
               "limit" => 2,
               "cursor" => cursor,
               "summary_from" => "2026-09-21",
               "summary_to" => "2026-10-20"
             })

    assert {:ok, %{cravings: [%{intensity: 5}]}} =
             GetCravingHistory.call(ctx.member_ctx, %{"filter" => "open"})

    assert {:ok, %{cravings: [%{intensity: 6}, %{intensity: 3}]}} =
             GetCravingHistory.call(ctx.member_ctx, %{"filter" => "resisted"})

    assert {:ok, %{cravings: [], summary: nil}} = GetCravingHistory.call(ctx.other_ctx, %{})

    assert {:error, :invalid_craving_filter} =
             GetCravingHistory.call(ctx.member_ctx, %{"filter" => "sad"})

    assert {:error, :invalid_craving_page_size} =
             GetCravingHistory.call(ctx.member_ctx, %{"limit" => "0"})

    assert {:error, :invalid_cursor} =
             GetCravingHistory.call(ctx.member_ctx, %{"cursor" => "nope"})
  end

  defp notified(user) do
    bypass_rls(fn ->
      Repo.aggregate(
        from(n in Notification, where: n.user_id == ^user.id and n.type == :craving_follow_up),
        :count
      )
    end)
  end
end
