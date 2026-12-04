defmodule Palee.Application.PostPresenter do
  @moduledoc """
  Posts and comments as the member app shows them (ADR-138, ADR-142): every
  post carries its origin (`club` › channel, or the author's `profile`), its
  audience, its author, its media (ADR-157), and what the viewer may do with it.
  """

  alias Palee.Application.{CoachBadges, MediaUrls, Mentions}
  alias Palee.{Community, Identity}

  # ADR-1040: who a guest of a post sees instead of a private account.
  @anonymous_id "00000000-0000-0000-0000-000000000000"

  def posts(posts, clubs, viewer_id) do
    authors = authors(Enum.map(posts, & &1.author_id))
    mentions = Mentions.present("club_post", posts)
    clubs_by_id = Map.new(clubs, &{&1.id, &1})

    Enum.flat_map(posts, fn post ->
      case Map.get(clubs_by_id, post.club_id) do
        nil -> []
        club -> [present(post, club, authors, mentions, viewer_id)]
      end
    end)
  end

  @doc """
  Public club posts of gyms the viewer may not belong to (box page,
  followed boxes): `boxes` are `Organizations.public_boxes/1` rows.
  """
  def public_box_posts(posts, boxes) do
    authors = authors(Enum.map(posts, & &1.author_id))
    mentions = Mentions.present("club_post", posts)
    boxes_by_id = Map.new(boxes, &{&1.organization_id, &1})

    Enum.flat_map(posts, fn post ->
      case Map.get(boxes_by_id, post.organization_id) do
        nil ->
          []

        box ->
          club = %{
            id: post.club_id,
            kind: "gym",
            name: box.name,
            organization_slug: box.slug,
            logo_url: box.logo_url,
            primary_color: box.primary_color
          }

          [
            post
            |> base(authors, mentions)
            |> Map.merge(%{
              origin: "club",
              club: club,
              channel: nil,
              pinned: false,
              hidden: false,
              can_delete: false,
              can_moderate: false,
              can_pin: false,
              can_report: false
            })
          ]
      end
    end)
  end

  @doc """
  ADR-1040 guest view: one club post as someone tagged in it from outside
  the club reads it (no channel, nothing to moderate). `club` is the face of
  the club (id, kind, name, organization_slug, logo_url, primary_color).
  """
  def guest_post(post, club, _viewer_id) do
    authors = authors([post.author_id])
    mentions = Mentions.present("club_post", [post])

    post
    |> base(authors, mentions)
    |> Map.merge(%{
      origin: "club",
      club: club,
      channel: nil,
      pinned: false,
      hidden: false,
      can_delete: false,
      can_moderate: false,
      can_pin: false,
      can_report: false
    })
  end

  @doc """
  ADR-1040 guest view: the comments under that post. Whoever has a private
  account shows as «Μέλος του club», without name or photo (`anonymous`);
  the guest's own comments stay theirs to delete.
  """
  def guest_comments(comments, viewer_id) do
    ids = comments |> Enum.map(& &1.author_id) |> Enum.uniq()
    open = ids |> Community.public_user_ids() |> MapSet.new() |> MapSet.put(viewer_id)
    authors = authors(Enum.filter(ids, &MapSet.member?(open, &1)))
    mentions = Mentions.present("club_comment", comments)

    comments
    |> Enum.filter(&is_nil(Map.get(&1, :hidden_at)))
    |> Enum.map(fn comment ->
      anonymous? = not MapSet.member?(open, comment.author_id)

      %{
        id: comment.id,
        post_id: comment.post_id,
        author:
          if(anonymous?,
            do: %{
              id: @anonymous_id,
              nickname: nil,
              avatar_url: nil,
              coach_badge: nil,
              anonymous: true
            },
            else: author(authors, comment.author_id)
          ),
        body: comment.body,
        mentions: Map.get(mentions, comment.id, []),
        inserted_at: comment.inserted_at,
        hidden: false,
        can_delete: comment.author_id == viewer_id,
        can_moderate: false,
        can_report: false
      }
    end)
  end

  @doc "Posts to followers or to everyone, by their authors (ADR-142)."
  def profile_posts(posts, viewer_id) do
    authors = authors(Enum.map(posts, & &1.author_id))
    mentions = Mentions.present("profile_post", posts)

    Enum.map(posts, fn post ->
      post
      |> base(authors, mentions)
      |> Map.merge(%{
        origin: "profile",
        club: nil,
        channel: nil,
        pinned: false,
        hidden: false,
        can_delete: post.author_id == viewer_id,
        can_moderate: false,
        can_pin: false,
        can_report: false
      })
    end)
  end

  @doc "Comments on a profile post: their author or the post's author removes them."
  def profile_comments(comments, post, viewer_id) do
    authors = authors(Enum.map(comments, & &1.author_id))
    mentions = Mentions.present("profile_comment", comments)

    Enum.map(comments, fn comment ->
      %{
        id: comment.id,
        post_id: comment.post_id,
        author: author(authors, comment.author_id),
        body: comment.body,
        mentions: Map.get(mentions, comment.id, []),
        inserted_at: comment.inserted_at,
        can_delete: viewer_id in [comment.author_id, post.author_id]
      }
    end)
  end

  @doc "Comments on a club post; `moderator?` is the viewer's standing in its channel."
  def comments(comments, club, viewer_id, moderator? \\ nil) do
    authors = authors(Enum.map(comments, & &1.author_id))
    mentions = Mentions.present("club_comment", comments)
    moderator? = if is_nil(moderator?), do: Community.can_moderate?(club.role), else: moderator?

    Enum.map(comments, fn comment ->
      %{
        id: comment.id,
        post_id: comment.post_id,
        author: author(authors, comment.author_id),
        body: comment.body,
        mentions: Map.get(mentions, comment.id, []),
        inserted_at: comment.inserted_at,
        hidden: not is_nil(Map.get(comment, :hidden_at)),
        can_delete: comment.author_id == viewer_id or moderator?,
        can_moderate: moderator?,
        can_report: comment.author_id != viewer_id
      }
    end)
  end

  defp present(post, club, authors, mentions, viewer_id) do
    channel = Enum.find(club.channels, &(&1.id == post.channel_id)) || %{kind: nil, name: nil}

    role =
      if is_map_key(channel, :id), do: Community.channel_role(club.role, channel), else: club.role

    post
    |> base(authors, mentions)
    |> Map.merge(%{
      origin: "club",
      club: %{
        id: club.id,
        kind: club.kind,
        name: club.name,
        organization_slug: club.organization_slug,
        logo_url: club.logo_url,
        primary_color: club.primary_color
      },
      channel: %{id: post.channel_id, kind: channel.kind, name: channel.name},
      pinned: not is_nil(post.pinned_at),
      hidden: not is_nil(post.hidden_at),
      can_delete: Community.can_delete_post?(post, viewer_id, role),
      can_moderate: Community.can_moderate?(role),
      can_pin: is_map_key(channel, :write_policy) and Community.can_pin?(channel, role),
      can_report: post.author_id != viewer_id
    })
  end

  defp base(post, authors, mentions) do
    %{
      id: post.id,
      audience: Map.get(post, :audience, "club_channel"),
      author: author(authors, post.author_id),
      body: post.body,
      # ADR-1040: what each @token in the body stands for, today.
      mentions: Map.get(mentions, post.id, []),
      attachment_type: post.attachment_type,
      attachment_id: post.attachment_id,
      attachment: public_snapshot(post.attachment),
      # ADR-157: photos or a video, in order; `media_status` other than
      # `ready` only ever reaches the author (and moderators).
      media: MediaUrls.present_post_media(post.author_id, Map.get(post, :media) || []),
      media_status: Map.get(post, :media_status) || "ready",
      # The live event card, filled by EventCards where the feed is read (ADR-153).
      event: nil,
      # The live product card of a «Προώθηση» post, filled by ProductCards (ADR-190).
      product: nil,
      kudos_count: post.kudos_count,
      comment_count: post.comment_count,
      kudos_by_me: post.kudos_by_me,
      inserted_at: post.inserted_at
    }
  end

  # The rung the entry had before it was posted is the author's business.
  defp public_snapshot(nil), do: nil
  defp public_snapshot(snapshot), do: Map.drop(snapshot, ["previous_visibility"])

  defp authors(ids) do
    ids
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> case do
      [] ->
        %{}

      ids ->
        # ADR-871: «Ανεξάρτητος coach», «Coach στο <box>» beside the name.
        badges = CoachBadges.lookup(nil, ids)

        ids
        |> Identity.list_by_ids()
        |> Map.new(&{&1.id, Map.put(&1, :coach_badge, Map.get(badges, &1.id))})
    end
  end

  defp author(authors, id) do
    case Map.get(authors, id) do
      nil ->
        %{id: id, nickname: nil, avatar_url: nil, coach_badge: nil}

      user ->
        %{
          id: id,
          nickname: user.nickname,
          avatar_url: Map.get(user, :avatar_url),
          coach_badge: user.coach_badge
        }
    end
  end
end
