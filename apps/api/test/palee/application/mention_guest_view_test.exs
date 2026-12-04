defmodule Palee.Application.MentionGuestViewTest do
  @moduledoc """
  ADR-1040 §2.4: someone tagged in a club post from outside the club reads
  that one post (and replies under it) for 30 days, sees private commenters
  as «Μέλος του club», and nothing when the club turned guest tags off.
  """

  use Palee.DataCase, async: false

  import Palee.AnalyticsHelpers
  import Palee.TestFixtures

  alias Palee.Application.{ClubScope, CommunityPosts, CommunityPreferences}

  setup do
    {organization, owner, owner_context} = organization_fixture()
    {member, member_context} = member_context(organization)
    {private, private_context} = member_context(organization)
    outsider = user_fixture()

    {:ok, [club]} = ClubScope.reachable(member_context)
    wod = Enum.find(club.channels, &(&1.kind == "wod"))

    %{
      organization: organization,
      owner: owner,
      owner_context: owner_context,
      member: member,
      member_context: member_context,
      private: private,
      private_context: private_context,
      outsider: outsider,
      club: club,
      wod: wod
    }
  end

  defp post!(c, body) do
    {:ok, post} = CommunityPosts.create(c.member_context, %{channel_id: c.wod.id, body: body})
    post
  end

  test "the tagged outsider reads the post with the club card and replies under it", c do
    me = %{user_id: c.outsider.id}
    other = post!(c, "χωρίς tag")
    post = post!(c, "Ευχαριστώ @[u:#{c.outsider.id}]")

    assert {:error, :not_found} = CommunityPosts.show(me, other.id)

    assert {:ok, %{guest: true, post: shown, club: card}} = CommunityPosts.show(me, post.id)
    assert shown.id == post.id
    assert shown.can_moderate == false
    assert card.id == c.club.id

    {:ok, _} =
      Palee.Application.SocialProfile.set_privacy(%{user_id: c.private.id}, %{
        private_account: true
      })

    {:ok, _} = CommunityPosts.comment(c.private_context, post.id, "καλώς ήρθες")
    assert {:ok, reply} = CommunityPosts.comment(me, post.id, "ευχαριστώ!")
    assert reply.can_delete

    assert {:ok, [first, second]} = CommunityPosts.comments(me, post.id)
    assert first.author.anonymous == true
    assert first.author.id == "00000000-0000-0000-0000-000000000000"
    assert second.author.id == c.outsider.id

    assert {:error, _} = CommunityPosts.comment(me, other.id, "όχι εδώ")
  end

  test "a club that turned guest tags off neither takes them nor opens its posts", c do
    me = %{user_id: c.outsider.id}
    post = post!(c, "Πάμε @[u:#{c.outsider.id}]")

    assert {:ok, %{guest_mentions: false}} =
             CommunityPreferences.set_guest_mentions(c.owner_context, c.club.id, false)

    assert {:error, :not_found} = CommunityPosts.show(me, post.id)

    assert {:error, :mention_not_allowed} =
             CommunityPosts.create(c.member_context, %{
               channel_id: c.wod.id,
               body: "@[u:#{c.outsider.id}]"
             })

    assert {:ok, _post} =
             CommunityPosts.create(c.member_context, %{
               channel_id: c.wod.id,
               body: "@[u:#{c.owner.id}]"
             })

    assert {:error, :forbidden} =
             CommunityPreferences.set_guest_mentions(c.member_context, c.club.id, true)
  end
end
