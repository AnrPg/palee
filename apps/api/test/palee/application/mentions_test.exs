defmodule Palee.Application.MentionsTest do
  @moduledoc """
  ADR-1040 under real Row Level Security: a tag is stored and tells its
  person once, blocks and «Ποιος μπορεί να με κάνει tag» are kept, an edit
  notifies only new people, «Αφαίρεση tag» takes the notification away and
  shows the name as plain text, and pushes read `@Name`.
  """

  use Palee.DataCase, async: false

  @moduletag :rls_enforced

  import Palee.TestFixtures
  import Ecto.Query

  alias Palee.Application.{Mentions, PeopleBlocks, SocialProfile}
  alias Palee.Identity.UserContext
  alias Palee.Notifications.Notification
  alias Palee.Repo

  setup do
    author = user_fixture()
    maria = user_fixture()
    %{author: author, maria: maria, ctx: UserContext.new(author)}
  end

  defp tag(user), do: "@[u:#{user.id}]"

  defp mentions_of(user) do
    Palee.Infrastructure.Tenancy.RepoContext.run(%{user_id: user.id}, fn ->
      Repo.all(
        from(n in Notification,
          where: n.user_id == ^user.id and n.type == :mentioned and is_nil(n.deleted_at)
        )
      )
    end)
  end

  defp save(ctx, source_id, text, opts \\ []) do
    with {:ok, plan} <- Mentions.prepare(ctx, "profile_post", source_id, text, opts) do
      Mentions.commit(ctx, plan, source_id || Ecto.UUID.generate())
    end
  end

  test "a tag is stored, tells its person once and reads as today's name", %{ctx: ctx} = c do
    source_id = Ecto.UUID.generate()
    text = "Τρομερό WOD με #{tag(c.maria)}!"

    assert :ok = save(ctx, source_id, text)
    assert [notification] = mentions_of(c.maria)
    assert notification.payload["source_kind"] == "profile_post"
    assert notification.payload["excerpt"] =~ "@#{c.maria.nickname}"

    # Saving the same text again tells nobody again.
    assert :ok = save(ctx, source_id, text)
    assert [_one] = mentions_of(c.maria)

    assert Mentions.plain_text(text) == "Τρομερό WOD με @#{c.maria.nickname}!"

    assert %{^source_id => [%{kind: "user", name: name, removed: false, href: href}]} =
             Mentions.present("profile_post", [%{id: source_id, body: text}])

    assert name == c.maria.nickname
    assert href == "/people/#{c.maria.id}"
  end

  test "an edit notifies only the people it adds", %{ctx: ctx} = c do
    nikos = user_fixture()
    source_id = Ecto.UUID.generate()

    assert :ok = save(ctx, source_id, "Με #{tag(c.maria)}")
    assert :ok = save(ctx, source_id, "Με #{tag(c.maria)} και #{tag(nikos)}")

    assert [_one] = mentions_of(c.maria)
    assert [_one] = mentions_of(nikos)
  end

  test "someone blocked either way can't be tagged", %{ctx: ctx} = c do
    {:ok, _} = PeopleBlocks.block(UserContext.new(c.maria), c.author.id)
    assert {:error, :mention_not_allowed} = save(ctx, nil, "Hi #{tag(c.maria)}")
    assert mentions_of(c.maria) == []
  end

  test "«Ποιος μπορεί να με κάνει tag»: nobody, and only people I follow", %{ctx: ctx} = c do
    maria_ctx = UserContext.new(c.maria)

    {:ok, %{mention_policy: "nobody"}} =
      SocialProfile.set_privacy(maria_ctx, %{mention_policy: "nobody"})

    assert {:error, :mention_not_allowed} = save(ctx, nil, tag(c.maria))

    {:ok, %{mention_policy: "following"}} =
      SocialProfile.set_privacy(maria_ctx, %{mention_policy: "following"})

    assert {:error, :mention_not_allowed} = save(ctx, nil, tag(c.maria))

    {:ok, _follow} = Palee.Application.Follows.follow(maria_ctx, "user", c.author.id)
    assert :ok = save(ctx, nil, tag(c.maria))
  end

  test "«Αφαίρεση tag»: the notification goes, the name stays as plain text, saving again keeps it off",
       %{ctx: ctx} = c do
    source_id = Ecto.UUID.generate()
    text = "Με #{tag(c.maria)}"
    assert :ok = save(ctx, source_id, text)

    assert [_mention] = Palee.Mentions.mentions_of_me(c.maria.id, ["profile_post"], nil, 10)
    assert :ok = Mentions.untag(UserContext.new(c.maria), "profile_post", source_id)
    assert mentions_of(c.maria) == []

    assert %{^source_id => [%{removed: true, href: nil}]} =
             Mentions.present("profile_post", [%{id: source_id, body: text}])

    assert :ok = save(ctx, source_id, text <> " ξανά")
    assert mentions_of(c.maria) == []

    # Nobody else can take someone's tag off.
    assert {:error, :not_found} = Mentions.untag(ctx, "profile_post", source_id)

    assert {:error, :not_found} =
             Mentions.untag(UserContext.new(c.maria), "profile_post", source_id)
  end

  test "profile posts and comments: tags notify, the post shows them, deleting takes them away",
       %{ctx: ctx} = c do
    alias Palee.Application.ProfilePosts

    assert {:ok, %{id: post_id, mentions: [%{id: maria_id}]}} =
             ProfilePosts.create(ctx, %{
               "audience" => "public",
               "body" => "WOD με #{tag(c.maria)}"
             })

    assert maria_id == c.maria.id
    assert [notification] = mentions_of(c.maria)
    assert notification.payload["url"] == "/people/#{c.author.id}?post=#{post_id}"

    # A token nobody stands for stops the post.
    assert {:error, :mention_target_not_found} =
             ProfilePosts.create(ctx, %{
               "audience" => "public",
               "body" => "@[u:#{Ecto.UUID.generate()}]"
             })

    nikos = user_fixture()

    assert {:ok, %{id: comment_id, mentions: [_]}} =
             ProfilePosts.comment(UserContext.new(c.maria), post_id, "Ναι #{tag(nikos)}")

    assert [_] = mentions_of(nikos)
    assert :ok = ProfilePosts.delete_comment(UserContext.new(c.maria), comment_id)
    assert mentions_of(nikos) == []

    assert :ok = ProfilePosts.delete(ctx, post_id)
    assert mentions_of(c.maria) == []
  end

  test "«Λίγα λόγια»: tags link but tell nobody, and count as names for the 150 characters",
       %{ctx: ctx} = c do
    bio = "Προπονούμαι με #{tag(c.maria)} " <> String.duplicate("x", 100)

    assert {:ok, %{bio: ^bio, bio_mentions: [%{id: maria_id}]}} =
             SocialProfile.put_card(ctx, %{bio: bio})

    assert maria_id == c.maria.id
    assert mentions_of(c.maria) == []

    assert {:error, %Ecto.Changeset{}} =
             SocialProfile.put_card(ctx, %{bio: String.duplicate("x", 151)})
  end

  test "Journal notes: tags link, tell nobody, and go with the note", %{ctx: ctx} = c do
    alias Palee.Application.JournalNotes

    assert {:ok, %{id: note_id, mentions: [%{id: maria_id}]}} =
             JournalNotes.create(ctx, %{"topic" => "thought", "body" => "Με #{tag(c.maria)}"})

    assert maria_id == c.maria.id
    assert mentions_of(c.maria) == []
    assert [_] = Palee.Mentions.mentions_of_me(c.maria.id, ["journal_note"], nil, 10)

    assert :ok = JournalNotes.delete(ctx, note_id)
    assert [] = Palee.Mentions.mentions_of_me(c.maria.id, ["journal_note"], nil, 10)
  end

  test "a group tag the field doesn't take, and the Palee team's limit", %{ctx: ctx} = c do
    assert {:error, :mention_special_not_allowed} = save(ctx, nil, "@[all]")

    {:ok, _} =
      Palee.Mentions.put_limits(%{max_per_text: 1, all_daily_limit: 3, hourly_notifications: 30})

    other = user_fixture()
    assert {:error, :too_many_mentions} = save(ctx, nil, "#{tag(c.maria)} #{tag(other)}")
  end

  test "a deleted text takes its notifications with it", %{ctx: ctx} = c do
    source_id = Ecto.UUID.generate()
    assert :ok = save(ctx, source_id, tag(c.maria))
    assert :ok = Mentions.forget(ctx, "profile_post", source_id)
    assert mentions_of(c.maria) == []
  end

  test "the list under the caret leaves out who refuses tags", %{ctx: ctx} = c do
    {:ok, _} = SocialProfile.set_privacy(UserContext.new(c.maria), %{mention_policy: "nobody"})
    {:ok, %{people: people}} = Mentions.suggest(ctx, c.maria.nickname, kind: "club_post")
    refute Enum.any?(people, &(&1.id == c.maria.id))

    # Group tags the field takes, matching what was typed; @all needs the right.
    {:ok, %{specials: specials}} = Mentions.suggest(ctx, "co", kind: "club_post")
    assert Enum.map(specials, & &1.special) == ["coaches"]

    {:ok, %{specials: specials}} = Mentions.suggest(ctx, "", kind: "club_post", may_all?: true)
    assert Enum.map(specials, & &1.special) == ["all", "coaches"]
  end
end
