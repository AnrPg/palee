defmodule Palee.Application.MessageAttachments do
  @moduledoc """
  ADR-1090: uploads and a location on a message, for person conversations
  and box threads alike.

  - `prepare/2` checks what a new message wants to carry: the writer's own
    uploads of message purposes, not yet attached, not rejected, and at most
    one location, within `MessageAttachments.compose/2`.
  - `initial/1` is the snapshot the message starts with; `attach/3` ties the
    uploads to the written message and refreshes it.
  - `refresh/1` recomputes a message's snapshot from its uploads, as their
    owner (the author), under the message's row lock; `MediaConsumers` runs
    it whenever an upload changes. It is idempotent.
  - `present/2` shows a snapshot with freshly signed URLs.

  A message is named by a ref `%{type, id, author_id, organization_id}`;
  `type` picks the store (`person_message` → `Conversations`,
  `messaging_message` → `Messaging`).
  """

  alias Palee.Application.{ConversationRealtime, MediaUrls, PostMedia, RealtimePublisher}
  alias Palee.{Conversations, Media, MessageAttachments, Messaging}

  @types ~w(person_message messaging_message)

  @doc """
  `params["media_ids"]` (uploads, in order) and `params["location"]`.
  Answers `%{media: [...], location: entry | nil}`.
  """
  def prepare(context, params, now \\ DateTime.utc_now())

  def prepare(%{user_id: user_id}, params, now) when is_binary(user_id) and is_map(params) do
    ids = Map.get(params, "media_ids") || []
    location = Map.get(params, "location")
    location = if is_map(location), do: string_keys(location), else: location

    with true <- is_list(ids) || {:error, :invalid_attachments},
         true <- Enum.all?(ids, &is_binary/1) || {:error, :invalid_attachments},
         true <- Enum.uniq(ids) == ids || {:error, :invalid_attachments},
         {:ok, location} <- location_entry(location, now),
         :ok <- MessageAttachments.compose(List.duplicate("image", length(ids)), count(location)),
         {:ok, media} <- uploads(user_id, ids),
         :ok <-
           MessageAttachments.compose(Enum.map(media, &Media.kind(&1.purpose)), count(location)) do
      {:ok, %{media: media, location: location}}
    end
  end

  def prepare(_context, _params, _now), do: {:error, :invalid_attachments}

  defp location_entry(nil, _now), do: {:ok, nil}

  defp location_entry(params, now) when is_map(params),
    do: MessageAttachments.location(params, now)

  defp location_entry(_params, _now), do: {:error, :invalid_message_location}

  # Controllers cast bodies into atom keys; the rules read string keys.
  defp string_keys(%{__struct__: _} = struct), do: struct |> Map.from_struct() |> string_keys()

  defp string_keys(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {to_string(key), value} end)

  defp count(nil), do: 0
  defp count(_location), do: 1

  defp uploads(_user_id, []), do: {:ok, []}

  defp uploads(user_id, ids) do
    with {:ok, ids} <- cast_ids(ids) do
      found = %{user_id: user_id} |> Media.list(:account, ids) |> Map.new(&{&1.id, &1})

      Enum.reduce_while(ids, {:ok, []}, fn id, {:ok, acc} ->
        case Map.get(found, id) do
          %{purpose: purpose, status: status, attached_at: nil} = media
          when status != "rejected" ->
            if purpose in Media.message_purposes(),
              do: {:cont, {:ok, [media | acc]}},
              else: {:halt, {:error, :invalid_media}}

          _other ->
            {:halt, {:error, :invalid_media}}
        end
      end)
      |> case do
        {:ok, media} -> {:ok, Enum.reverse(media)}
        error -> error
      end
    end
  end

  defp cast_ids(ids) do
    Enum.reduce_while(ids, {:ok, []}, fn id, {:ok, acc} ->
      case Ecto.UUID.cast(id) do
        {:ok, id} -> {:cont, {:ok, [id | acc]}}
        :error -> {:halt, {:error, :invalid_media}}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, Enum.reverse(ids)}
      error -> error
    end
  end

  @doc "The attachment fields a new message starts with."
  def initial(%{media: media, location: location}) do
    entries = Enum.map(media, &PostMedia.entry/1) ++ List.wrap(location)
    fields(entries)
  end

  @doc "The columns a message stores for these entries."
  def fields(entries) do
    %{
      attachments: entries,
      attachments_status: MessageAttachments.status(entries),
      attachments_text: MessageAttachments.searchable_text(entries)
    }
  end

  @doc "Whether prepared attachments hold anything."
  def any?(%{media: media, location: location}), do: media != [] or not is_nil(location)

  @doc """
  Ties the uploads to the message they were prepared for, then refreshes
  it. Replaying the same message finds them attached already.
  """
  def attach(%{media: []}, _context, _ref), do: :ok

  def attach(%{media: media}, %{user_id: user_id}, ref) do
    ids = Enum.map(media, & &1.id)
    attachment = %{type: ref.type, id: ref.id, organization_id: Map.get(ref, :organization_id)}

    {:ok, attached} =
      Media.attach(%{user_id: user_id}, :account, ids, attachment, DateTime.utc_now())

    already =
      %{user_id: user_id}
      |> Media.list(:account, ids)
      |> Enum.count(&(&1.attached_type == ref.type and &1.attached_id == ref.id))

    if attached == length(ids) or already == length(ids) do
      _result = refresh(ref)
      :ok
    else
      {:error, :invalid_media}
    end
  end

  @doc "The message an upload belongs to, as `refresh/1` takes it, or nil."
  def ref_of(%{attached_type: type, attached_id: id} = media) when type in @types do
    %{
      type: type,
      id: id,
      organization_id: Map.get(media, :attached_organization_id),
      author_id: media.owner_id
    }
  end

  def ref_of(_media), do: nil

  @doc "Recomputes the message's snapshot from its uploads; tells the readers when it changed."
  def refresh(nil), do: {:ok, :none}

  def refresh(ref) do
    case update(ref, &recompute(ref, &1)) do
      {:ok, before, later} ->
        if before.attachments != later.attachments, do: announce(ref, later)
        {:ok, later}

      {:error, :not_found} ->
        {:ok, :gone}

      error ->
        error
    end
  end

  defp recompute(ref, message) do
    entries = message.attachments || []
    ids = MessageAttachments.upload_ids(entries)
    found = %{user_id: ref.author_id} |> Media.list(:account, ids) |> Map.new(&{&1.id, &1})

    entries =
      Enum.map(entries, fn
        %{"kind" => "location"} = location ->
          location

        %{"id" => id} = old ->
          if media = Map.get(found, id),
            do: PostMedia.entry(media),
            else: Map.put(old, "status", "missing")
      end)

    {:ok, fields(entries)}
  end

  @doc """
  Changes the live location of the author's own message: `{:move, params}`
  or `:stop`. Answers the updated message.
  """
  def live(%{user_id: user_id}, ref, action, now \\ DateTime.utc_now()) do
    result =
      update(ref, fn message ->
        with true <- message_author(message) == user_id || {:error, :not_found},
             %{} = live <-
               MessageAttachments.live_entry(message.attachments) || {:error, :not_found},
             {:ok, live} <- live_change(live, action, now) do
          {:ok, fields(MessageAttachments.put_live(message.attachments, live))}
        end
      end)

    case result do
      {:ok, _before, later} ->
        announce(ref, later)
        {:ok, later}

      error ->
        error
    end
  end

  defp live_change(live, {:move, params}, now),
    do: MessageAttachments.move(live, string_keys(params), now)

  defp live_change(live, :stop, now), do: {:ok, MessageAttachments.stop(live, now)}

  defp message_author(%{author_id: id}), do: id
  defp message_author(%{sender_id: id}), do: id

  @doc "A message's attachments as a reader sees them, URLs signed for the author's uploads."
  def present(entries, author_id) when is_list(entries) do
    Enum.map(entries, fn
      %{"kind" => "location"} = location ->
        %{
          kind: "location",
          mode: location["mode"],
          lat: location["lat"],
          lng: location["lng"],
          accuracy_m: location["accuracy_m"],
          label: location["label"],
          live_until: location["live_until"],
          updated_at: location["updated_at"]
        }

      entry ->
        [shown] = MediaUrls.present_post_media(author_id, [entry])
        shown
    end)
  end

  def present(_entries, _author_id), do: []

  defp update(%{type: "person_message"} = ref, fun),
    do: Conversations.update_message_attachments(%{user_id: ref.author_id}, ref.id, fun)

  defp update(%{type: "messaging_message"} = ref, fun),
    do:
      Messaging.update_message_attachments(
        %{organization_id: ref.organization_id, user_id: ref.author_id},
        ref.id,
        fun
      )

  defp announce(%{type: "person_message"}, message) do
    case Conversations.get(%{user_id: message.author_id}, message.conversation_id) do
      %{} = conversation -> ConversationRealtime.message_updated(conversation, message)
      nil -> :ok
    end
  end

  defp announce(%{type: "messaging_message"}, message) do
    RealtimePublisher.broadcast(
      "chat:#{message.organization_id}:thread:#{message.thread_id}",
      "message_updated",
      %{
        thread_id: message.thread_id,
        message_id: message.id
      }
    )
  end
end
