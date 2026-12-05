defmodule Palee.Application.ThreadMessageSearch do
  @moduledoc """
  ADR-1090 for box, coach and class threads (`Palee.Messaging`): search
  inside one thread the reader may read, and the author's live location.
  Runs inside the controller's tenant context.
  """

  alias Palee.Application.MessageAttachments
  alias Palee.Messaging
  alias Palee.MessageAttachments, as: Attachments

  @default_limit 20
  @max_limit 50

  @doc """
  Messages of the thread whose text or attachment names hold `q`, newest
  first, each with a snippet; `cursor` is the previous page's
  `next_cursor`.
  """
  def search(user_id, thread_id, params) do
    limit = limit(Map.get(params, "limit"))

    with {:ok, thread} <- Messaging.get_thread(thread_id, user_id),
         {:ok, query} <- Attachments.normalize_query(Map.get(params, "q")),
         {:ok, before} <- cursor(Map.get(params, "cursor")) do
      rows =
        Messaging.search_messages(thread.id, Attachments.like_pattern(query), before, limit + 1)

      {page, rest} = Enum.split(rows, limit)

      {:ok,
       %{
         query: query,
         results: Enum.map(page, &hit(&1, query, user_id)),
         next_cursor:
           if(rest != [] and page != [], do: Integer.to_string(List.last(page).sequence_number))
       }}
    end
  end

  defp hit(message, query, user_id) do
    {field, snippet, kind} = matched(message, query)

    %{
      message_id: message.id,
      thread_id: message.thread_id,
      sender_id: message.sender_id,
      mine: message.sender_id == user_id,
      created_at: message.inserted_at,
      field: field,
      attachment_kind: kind,
      snippet: snippet
    }
  end

  defp matched(message, query) do
    case Attachments.snippet(message.body, query) do
      [_ | _] = snippet ->
        {"body", snippet, nil}

      nil ->
        named =
          Enum.find_value(message.attachments || [], fn entry ->
            name = entry["file_name"] || entry["label"]
            snippet = name && Attachments.snippet(name, query)
            snippet && {"attachment", snippet, entry["kind"]}
          end)

        named || {"body", [%{text: String.slice(message.body, 0, 80), match: false}], nil}
    end
  end

  @doc "The author moves (`params`) or stops (`:stop`) their live location."
  def live_location(user_id, thread_id, message_id, action) do
    with {:ok, thread} <- Messaging.get_thread(thread_id, user_id),
         %{thread_id: ^thread_id, sender_id: ^user_id} <-
           Messaging.get_message(message_id) || {:error, :not_found} do
      MessageAttachments.live(
        %{user_id: user_id},
        %{
          type: "messaging_message",
          id: message_id,
          author_id: user_id,
          organization_id: thread.organization_id
        },
        if(action == :stop, do: :stop, else: {:move, action})
      )
    else
      %{} -> {:error, :not_found}
      error -> error
    end
  end

  defp limit(nil), do: @default_limit
  defp limit(value) when is_integer(value), do: value |> max(1) |> min(@max_limit)

  defp limit(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> limit(number)
      _invalid -> @default_limit
    end
  end

  defp limit(_value), do: @default_limit

  defp cursor(nil), do: {:ok, nil}
  defp cursor(""), do: {:ok, nil}

  defp cursor(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> {:ok, number}
      _invalid -> {:error, :invalid_cursor}
    end
  end

  defp cursor(_value), do: {:error, :invalid_cursor}
end
