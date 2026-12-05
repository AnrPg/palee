defmodule Palee.Application.CommunityPosts do
  @moduledoc """
  Posting in a club (ADR-138, M7; ADR-143): compose with an optional journal
  attachment, moderation (D8), kudos and comments. Staff may make a post
  public (ADR-142): it then also shows on the box page and to its followers.

  The club is the one the channel or post belongs to, among those the request
  reaches (`ClubScope.reachable/1`): a gym route reaches its gym's clubs, a
  personal route also the open clubs the member joined elsewhere. Writes run
  in the scope of the gym that runs the club; a member group's admins
  moderate inside their group. Every change is announced on the club's
  realtime topic.

  ADR-157, ADR-1070: a post may carry up to twenty photos, videos and GIFs (`media_ids`,
  the author's uploads, in order), still processing when it is published.
  Deleting a post deletes its uploads.
  """

  alias Palee.Application.{
    ClubMembers,
    ClubScope,
    FirstPostWelcome,
    Mentions,
    PostAttachment,
    PostMedia,
    PostPresenter,
    RealtimePublisher
  }

  alias Palee.Application.Shop.ProductCards
  alias Palee.{Community, Organizations}

  def create(%{user_id: user_id} = context, params) do
    audience = param(params, :audience)

    with {:ok, clubs} <- ClubScope.reachable(context),
         {:ok, club, channel} <- ClubScope.find_channel(clubs, param(params, :channel_id)),
         {:ok, attachment} <- attachment(user_id, params),
         {:ok, media} <- PostMedia.prepare(context, param(params, :media_ids)),
         attrs =
           attachment
           |> Map.merge(PostMedia.initial(media))
           |> Map.merge(%{
             body: param(params, :body),
             audience: audience,
             client_operation_id: param(params, :client_operation_id)
           }),
         write = ClubScope.write_context(club, context),
         {:ok, mentions} <-
           Mentions.prepare(
             write,
             "club_post",
             nil,
             attrs.body,
             mention_opts(context, club, channel)
           ),
         {:ok, post} <-
           Community.create_post(write, channel, club.role, channel.participant, attrs),
         :ok <- attach_media(media, context, write, club, channel, post) do
      :ok = Mentions.commit(write, put_url(mentions, club, post.id), post.id)
      _ = PostAttachment.mark_posted(user_id, post)
      announce(club, "post_created", post)
      _ = FirstPostWelcome.enqueue(user_id, post.id, club.organization_id)
      reload(context, club, post.id)
    end
  end

  # The uploads join the post; if another post took one meanwhile, this
  # post goes again.
  defp attach_media(media, context, write, club, channel, post) do
    case PostMedia.attach(media, context, PostMedia.ref("community_post", post)) do
      :ok ->
        :ok

      {:error, reason} ->
        _ = Community.delete_post(write, post, role(club, channel), DateTime.utc_now())
        {:error, reason}
    end
  end

  def delete(context, post_id, now \\ DateTime.utc_now()) do
    with {:ok, club, channel, post} <- load(context, post_id),
         {:ok, _deleted} <-
           Community.delete_post(write(club, context), post, role(club, channel), now) do
      :ok = Mentions.forget(write(club, context), "club_post", post.id)
      PostAttachment.restore(post.author_id, post)
      :ok = PostMedia.release(post)
      announce(club, "post_deleted", post)
      :ok
    end
  end

  def hide(context, post_id, hidden?, now \\ DateTime.utc_now()) do
    with {:ok, club, channel, post} <- load(context, post_id),
         {:ok, _post} <-
           Community.hide_post(write(club, context), post, role(club, channel), hidden?, now) do
      announce(club, "post_updated", post)
      reload(context, club, post.id)
    end
  end

  def pin(context, post_id, pinned?, now \\ DateTime.utc_now()) do
    with {:ok, club, channel, post} <- load(context, post_id),
         {:ok, _post} <-
           Community.pin_post(
             write(club, context),
             post,
             channel,
             role(club, channel),
             pinned?,
             now
           ) do
      announce(club, "post_updated", post)
      reload(context, club, post.id)
    end
  end

  def kudos(context, post_id, on?) do
    with {:ok, club, _channel, post} <- load(context, post_id),
         :ok <- Community.set_kudos(write(club, context), post, on?) do
      announce(club, "post_updated", post)
      reload(context, club, post.id)
    end
  end

  @guest_days 30

  @doc """
  ADR-1040 «Με αναφέρουν»: of these club posts, those the viewer reads in the
  feed (their clubs, visible to them), as the feed presents them.
  """
  def readable(context, post_ids) do
    with {:ok, clubs} <- ClubScope.reachable(context) do
      posts =
        Enum.flat_map(post_ids, fn id ->
          with {:ok, post} <- Community.find_post(context, id),
               {:ok, club, channel} <- ClubScope.find_channel(clubs, post.channel_id),
               true <- visible?(post, club, channel, context.user_id) do
            [post]
          else
            _no -> []
          end
        end)

      posts
      |> PostPresenter.posts(clubs, context.user_id)
      |> ProductCards.attach(clubs |> Enum.map(& &1.organization_id) |> Enum.uniq())
    else
      _error -> []
    end
  end

  @doc """
  One club post (a notification's `?post=`). Someone in the club reads it as
  in the feed; someone tagged in it (or in one of its comments) from outside
  the club reads that one post for #{@guest_days} days as its guest
  (ADR-1040 §2.4), with the club's card, unless the club turned that off.
  """
  def show(context, post_id) do
    case load(context, post_id) do
      {:ok, club, _channel, post} ->
        with {:ok, presented} <- reload(context, club, post.id),
             do: {:ok, %{post: presented, guest: false, club: nil}}

      {:error, _reason} = error ->
        case guest_load(context, post_id) do
          {:ok, club, post, _scope} ->
            face = club_face(club)

            {:ok,
             %{
               post: PostPresenter.guest_post(post, face, context.user_id),
               guest: true,
               club: guest_card(club, face)
             }}

          _none ->
            error
        end
    end
  end

  def comments(%{user_id: user_id} = context, post_id) do
    case load(context, post_id) do
      {:ok, club, channel, post} ->
        member_comments(context, user_id, club, channel, post)

      {:error, _reason} = error ->
        case guest_load(context, post_id) do
          {:ok, _club, post, scope} ->
            {:ok, PostPresenter.guest_comments(Community.list_comments(scope, post.id), user_id)}

          _none ->
            error
        end
    end
  end

  defp member_comments(context, user_id, club, channel, post) do
    hidden_for_me = MapSet.new(Community.reported_ids(context, user_id, "comment"))
    moderator? = Community.can_moderate?(role(club, channel))

    shown =
      context
      |> Community.list_comments(post.id)
      |> Enum.reject(&MapSet.member?(hidden_for_me, &1.id))
      |> Enum.filter(&(is_nil(&1.hidden_at) or moderator? or &1.author_id == user_id))

    {:ok, PostPresenter.comments(shown, club, user_id, moderator?)}
  end

  def comment(context, post_id, body) do
    case load(context, post_id) do
      {:ok, _club, _channel, _post} -> member_comment(context, post_id, body)
      {:error, _reason} = error -> guest_comment(context, post_id, body, error)
    end
  end

  # A guest replies only under the post they were tagged in.
  defp guest_comment(%{user_id: user_id} = context, post_id, body, error) do
    case guest_load(context, post_id) do
      {:ok, club, post, scope} ->
        opts = [organization_id: club.organization_id, place: club.name]

        with {:ok, mentions} <- Mentions.prepare(scope, "club_comment", nil, body, opts),
             {:ok, comment} <- Community.add_comment(scope, post, body) do
          :ok = Mentions.commit(scope, put_url(mentions, club, post.id), comment.id)
          announce(club, "post_updated", post)
          [presented] = PostPresenter.guest_comments([comment], user_id)
          {:ok, presented}
        end

      _none ->
        error
    end
  end

  defp member_comment(%{user_id: user_id} = context, post_id, body) do
    with {:ok, club, channel, post} <- load(context, post_id),
         :ok <- can_comment(channel),
         write = write(club, context),
         {:ok, mentions} <-
           Mentions.prepare(
             write,
             "club_comment",
             nil,
             body,
             mention_opts(context, club, channel)
           ),
         {:ok, comment} <- Community.add_comment(write, post, body) do
      :ok = Mentions.commit(write, put_url(mentions, club, post.id), comment.id)
      announce(club, "post_updated", post)
      moderator? = Community.can_moderate?(role(club, channel))
      [presented] = PostPresenter.comments([comment], club, user_id, moderator?)
      {:ok, presented}
    end
  end

  def delete_comment(context, comment_id, now \\ DateTime.utc_now()) do
    with {:ok, club, channel, post, comment} <- load_comment(context, comment_id),
         :ok <-
           Community.delete_comment(write(club, context), comment.id, role(club, channel), now) do
      :ok = Mentions.forget(write(club, context), "club_comment", comment.id)
      announce(club, "post_updated", post)
      :ok
    end
  end

  def hide_comment(context, comment_id, hidden?, now \\ DateTime.utc_now()) do
    with {:ok, club, channel, post, comment} <- load_comment(context, comment_id),
         :ok <-
           Community.hide_comment(
             write(club, context),
             comment,
             role(club, channel),
             hidden?,
             now
           ) do
      announce(club, "post_updated", post)
      :ok
    end
  end

  @doc "A post in the request's reach, with its club and channel as they apply to the member."
  def load(context, post_id) do
    with {:ok, clubs} <- ClubScope.reachable(context),
         {:ok, post} <- Community.find_post(context, post_id),
         {:ok, club, channel} <- ClubScope.find_channel(clubs, post.channel_id),
         true <- visible?(post, club, channel, context.user_id) || {:error, :not_found} do
      {:ok, club, channel, post}
    end
  end

  @doc "A comment in the request's reach, with its post, club and channel."
  def load_comment(context, comment_id) do
    with %{} = comment <- Community.get_comment(context, comment_id) || {:error, :not_found},
         {:ok, club, channel, post} <- load(context, comment.post_id) do
      {:ok, club, channel, post, comment}
    end
  end

  # ADR-1040 §2.4: the post, read in its box's scope, when the person holds an
  # active tag in it or in one of its comments from the last 30 days and its
  # club still lets people outside it be tagged.
  defp guest_load(%{user_id: user_id}, post_id) do
    since = DateTime.add(DateTime.utc_now(), -@guest_days * 86_400)

    with {:ok, post_id} <- Ecto.UUID.cast(post_id) do
      user_id
      |> Mentions.guest_tags(since)
      |> Enum.find_value({:error, :not_found}, fn tag ->
        scope = %{organization_id: tag.organization_id, user_id: user_id}

        with true <- grants?(scope, tag, post_id),
             {:ok, post} <- Community.find_post(scope, post_id),
             true <- is_nil(post.hidden_at),
             %{guest_mentions: true, archived_at: nil} = club <-
               Community.get_club(scope, post.club_id) do
          {:ok, club, post, scope}
        else
          _no -> nil
        end
      end)
    end
  end

  defp grants?(_scope, %{source_kind: "club_post", source_id: id}, id), do: true

  defp grants?(scope, %{source_kind: "club_comment", source_id: comment_id}, post_id),
    do: match?(%{post_id: ^post_id}, Community.get_comment(scope, comment_id))

  defp grants?(_scope, _tag, _post_id), do: false

  # What the guest sees of the club: its name and its box (logo, page).
  defp club_face(club) do
    box = club.organization_id |> List.wrap() |> Organizations.public_boxes() |> List.first()

    %{
      id: club.id,
      kind: club.kind,
      name: club.name || (box && box.name),
      organization_slug: box && box.slug,
      logo_url: box && box.logo_url,
      primary_color: box && box.primary_color
    }
  end

  # The club card under the post: what the club already shows publicly.
  defp guest_card(club, face) do
    box = club.organization_id |> List.wrap() |> Organizations.public_boxes() |> List.first()

    %{
      id: club.id,
      kind: club.kind,
      name: face.name,
      description: club.description,
      join_policy: club.join_policy,
      box:
        box &&
          %{
            organization_id: box.organization_id,
            slug: box.slug,
            name: box.name,
            logo_url: box.logo_url,
            provider_kind: box.provider_kind && to_string(box.provider_kind)
          }
    }
  end

  # Whoever cannot write in a proposed or archived group cannot comment there either.
  defp can_comment(%{kind: "member_group", can_post: false}),
    do: {:error, :cannot_post_in_channel}

  defp can_comment(_channel), do: :ok

  # Hidden posts, and posts whose media are not ready (ADR-157), show to
  # their author and to those who moderate the channel.
  defp visible?(post, club, channel, user_id) do
    (is_nil(post.hidden_at) and Community.post_media_visible?(post, user_id)) or
      post.author_id == user_id or Community.can_moderate?(role(club, channel))
  end

  # ADR-1040: tags in a club's texts belong to the box that runs the club;
  # the notification names the club and opens the post. `@all` is the club's
  # (or the member group's) people, written only by those who moderate it;
  # `@coaches` the box's coaches; `@class` the people of one class.
  defp mention_opts(%{user_id: user_id} = context, club, channel) do
    all = fn -> channel_people(context, club, channel) end

    [
      organization_id: club.organization_id,
      place: club.name,
      may_all?: Community.can_moderate?(role(club, channel)),
      may_class?: Mentions.class_rule(club.organization_id, user_id),
      expand: Mentions.group_expander(club.organization_id, all),
      insiders:
        if(Map.get(club, :guest_mentions, true) == false,
          do: fn -> ClubMembers.member_ids(context, club) end
        )
    ]
  end

  defp channel_people(context, club, %{kind: "member_group"} = channel) do
    club
    |> ClubScope.write_context(context)
    |> Community.group_members(channel.id)
    |> Enum.filter(&Community.group_member?/1)
    |> Enum.map(& &1.user_id)
  end

  defp channel_people(context, club, _channel), do: ClubMembers.member_ids(context, club)

  defp put_url(plan, club, post_id),
    do: %{plan | opts: Keyword.put(plan.opts, :url, post_url(club, post_id))}

  defp post_url(club, post_id), do: "/clubs/#{club.id}?post=#{post_id}"

  defp role(club, channel), do: Community.channel_role(club.role, channel)
  defp write(club, context), do: ClubScope.write_context(club, context)

  defp reload(context, club, post_id) do
    with {:ok, post} <- Community.find_post(context, post_id) do
      [presented] =
        [post]
        |> PostPresenter.posts([club], context.user_id)
        |> ProductCards.attach([club.organization_id])

      {:ok, presented}
    end
  end

  defp attachment(user_id, params) do
    case {param(params, :attachment_type), param(params, :attachment_id)} do
      {nil, nil} ->
        {:ok, %{}}

      {type, id} when is_binary(type) and is_binary(id) ->
        PostAttachment.snapshot(user_id, type, id)

      _half ->
        {:error, :attachment_not_shareable}
    end
  end

  defp announce(club, event, post) do
    RealtimePublisher.broadcast("community:club:#{club.id}", event, %{
      post_id: post.id,
      channel_id: post.channel_id
    })
  end

  defp param(params, key), do: Map.get(params, key, Map.get(params, Atom.to_string(key)))
end
