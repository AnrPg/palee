defmodule Palee.Application.JournalNudgesTest do
  @moduledoc """
  ADR-1000 under real Row Level Security: the first Journal entry keeps its
  one-tap mood, pushes respect week one, «never» and today's activity, the
  Feed card holds one slot a day with a 3-day snooze, the summary counts
  the person's own entries, and the Palee tier lists public posts.
  """

  use Palee.DataCase, async: false

  @moduletag :rls_enforced

  import Palee.TestFixtures
  import Ecto.Query

  alias Palee.Application.{GetCommunityFeed, JournalNotes, JournalNudges, ProfilePosts}
  alias Palee.Identity.UserContext
  alias Palee.Journal.NudgeStore
  alias Palee.Notifications.Notification
  alias Palee.Repo

  setup do
    member = user_fixture()
    %{member: member, ctx: UserContext.new(member)}
  end

  defp aged(%{id: id} = user, days) do
    at =
      NaiveDateTime.add(NaiveDateTime.utc_now(), -days * 86_400)
      |> NaiveDateTime.truncate(:second)

    Repo.update_all(from(u in "users", where: u.id == type(^id, :binary_id)),
      set: [inserted_at: at]
    )

    %{user | inserted_at: at}
  end

  defp today(user) do
    zone = user.time_zone || Palee.TimeZones.ZonedTime.default_zone()
    DateTime.utc_now() |> DateTime.shift_zone!(zone) |> DateTime.to_date()
  end

  defp pushes(user, type \\ :journal_nudge) do
    NudgeStore.as_user(user.id, fn ->
      Repo.aggregate(
        from(n in Notification, where: n.user_id == ^user.id and n.type == ^type),
        :count
      )
    end)
  end

  test "the tour's first entry: a mood note keeps its feel without a class", ctx do
    assert {:ok, note} =
             JournalNotes.create(ctx.ctx, %{
               "topic" => "mood",
               "body" => "Πρώτη μέρα",
               "feel" => 3
             })

    assert note.feel == 3

    assert {:error, %Ecto.Changeset{}} =
             JournalNotes.create(ctx.ctx, %{"topic" => "goal", "body" => "x", "feel" => 2})
  end

  test "week one: day 1 sends once; writing today or «never» keeps it quiet", ctx do
    member = aged(ctx.member, 1)
    day = today(member)

    assert :ok = JournalNudges.send(member.id, day, "first_week")
    assert pushes(member) == 1
    assert :skip = JournalNudges.send(member.id, day, "first_week")
    assert pushes(member) == 1

    other = aged(user_fixture(), 3)

    {:ok, _note} =
      JournalNotes.create(UserContext.new(other), %{"topic" => "thought", "body" => "ok"})

    assert :skip = JournalNudges.send(other.id, today(other), "first_week")

    quiet = aged(user_fixture(), 1)
    assert {:ok, "never"} = JournalNudges.put_frequency(UserContext.new(quiet), "never")
    assert {:ok, "never"} = JournalNudges.frequency(UserContext.new(quiet))
    assert :skip = JournalNudges.send(quiet.id, today(quiet), "first_week")

    assert {:error, %Ecto.Changeset{}} =
             JournalNudges.put_frequency(UserContext.new(quiet), "daily")
  end

  test "the planner schedules day 1 inside the 17:00–21:30 window", ctx do
    member = aged(ctx.member, 1)
    now = DateTime.utc_now()

    assert {:ok, "first_week", at} = JournalNudges.plan_user(member, now)

    local = DateTime.shift_zone!(at, member.time_zone || Palee.TimeZones.ZonedTime.default_zone())
    minute = local.hour * 60 + local.minute
    assert minute >= 17 * 60 and minute < 21 * 60 + 30
  end

  test "Feed card: «Πες γεια» for a new account, ✕ closes the day's slot", ctx do
    member = aged(ctx.member, 2)
    context = UserContext.new(member)

    assert {:ok, %{kind: "hello"}} = JournalNudges.card(context)
    assert {:ok, %{kind: "hello"}} = JournalNudges.card(context)
    assert :ok = JournalNudges.dismiss_card(context)
    assert {:ok, nil} = JournalNudges.card(context)
  end

  test "Feed card: the day's question once the person has posted", ctx do
    member = aged(ctx.member, 40)
    context = UserContext.new(member)

    {:ok, _post} = ProfilePosts.create(context, %{"audience" => "public", "body" => "Γεια!"})
    # Posting counts as today's activity, so no card today.
    assert {:ok, nil} = JournalNudges.card(context)

    stranger = aged(user_fixture(), 40)
    {:ok, card} = JournalNudges.card(UserContext.new(stranger))
    assert card.kind in ["hello", "day"]
  end

  test "summary: this week's entries and the streak are the person's own", ctx do
    {:ok, _} = JournalNotes.create(ctx.ctx, %{"topic" => "thought", "body" => "one"})
    {:ok, _} = JournalNotes.create(ctx.ctx, %{"topic" => "goal", "body" => "two"})

    assert {:ok, %{week: %{notes: 2, entries: 2}, streak: %{this_week: 2, goal: 3}}} =
             JournalNudges.summary(ctx.ctx)

    other = UserContext.new(user_fixture())
    assert {:ok, %{week: %{notes: 0}}} = JournalNudges.summary(other)
  end

  test "Feed «Palee» tier: public posts from everyone, «Φίλοι» only people you follow", ctx do
    author = user_fixture()

    {:ok, post} =
      ProfilePosts.create(UserContext.new(author), %{"audience" => "public", "body" => "Hi Palee"})

    assert {:ok, %{posts: posts}} = GetCommunityFeed.call(ctx.ctx, %{tier: "palee"})
    assert Enum.any?(posts, &(&1.id == post.id))

    assert {:ok, %{posts: friends}} = GetCommunityFeed.call(ctx.ctx, %{tier: "friends"})
    refute Enum.any?(friends, &(&1.id == post.id))
  end

  test "first post: followers are asked to say hi, a second post asks nobody", ctx do
    author = user_fixture()
    author_ctx = UserContext.new(author)
    {:ok, _} = Palee.Application.Follows.follow(ctx.ctx, "user", author.id)

    {:ok, first} = ProfilePosts.create(author_ctx, %{"audience" => "public", "body" => "Πρώτη"})
    assert :ok = Palee.Application.FirstPostWelcome.call(author.id, first.id, nil)
    assert pushes(ctx.member, :community_first_post) == 1

    {:ok, second} =
      ProfilePosts.create(author_ctx, %{"audience" => "public", "body" => "Δεύτερη"})

    assert :ok = Palee.Application.FirstPostWelcome.call(author.id, second.id, nil)
    assert pushes(ctx.member, :community_first_post) == 1
  end
end
