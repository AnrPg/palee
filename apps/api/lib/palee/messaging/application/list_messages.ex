defmodule Palee.Messaging.Application.ListMessages do
  alias Palee.Messaging.Domain.ThreadPolicy
  alias Palee.Messaging.{MessageStore, ThreadStore}

  @default_limit 50
  @maximum_limit 100
  @around 15

  def call(thread_id, params \\ %{}) do
    case ThreadStore.get_thread_with_participants(thread_id) do
      nil ->
        {:error, :not_found}

      thread ->
        actor_id = Map.get(params, :actor_id)

        with :ok <- authorize(actor_id, thread) do
          case Map.get(params, :around_id) do
            nil -> page(thread_id, params)
            around_id -> around(thread_id, around_id)
          end
        end
    end
  end

  defp page(thread_id, params) do
    with {:ok, pagination} <- normalize_pagination(thread_id, params) do
      {:ok, MessageStore.list_messages(thread_id, pagination)}
    end
  end

  # ADR-1090: a jump to a message shows #{@around} on each side of it.
  defp around(thread_id, around_id) do
    with {:ok, around_id} <- normalize_before_id(thread_id, around_id),
         %{} = message <- MessageStore.get_message(around_id) do
      older = MessageStore.list_messages(thread_id, %{limit: @around, before_id: around_id})
      newer = MessageStore.list_messages(thread_id, %{limit: @around, after_id: around_id})
      {:ok, older ++ [message | newer]}
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  defp authorize(nil, _thread), do: :ok
  defp authorize(actor_id, thread), do: ThreadPolicy.can_read?(actor_id, thread)

  defp normalize_pagination(thread_id, params) do
    with {:ok, limit} <- normalize_limit(Map.get(params, :limit)),
         {:ok, before_id} <- normalize_before_id(thread_id, Map.get(params, :before_id)),
         {:ok, after_id} <- normalize_before_id(thread_id, Map.get(params, :after_id)) do
      {:ok, %{limit: limit, before_id: before_id, after_id: after_id}}
    end
  end

  defp normalize_limit(nil), do: {:ok, @default_limit}

  defp normalize_limit(value) when is_integer(value) and value in 1..@maximum_limit,
    do: {:ok, value}

  defp normalize_limit(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, ""} -> normalize_limit(integer)
      _other -> {:error, :bad_request}
    end
  end

  defp normalize_limit(_value), do: {:error, :bad_request}

  defp normalize_before_id(_thread_id, nil), do: {:ok, nil}

  defp normalize_before_id(thread_id, before_id) when is_binary(before_id) do
    case Ecto.UUID.cast(before_id) do
      {:ok, uuid} ->
        case MessageStore.get_message(uuid) do
          %{thread_id: ^thread_id} -> {:ok, uuid}
          _other -> {:error, :bad_request}
        end

      :error ->
        {:error, :bad_request}
    end
  end

  defp normalize_before_id(_thread_id, _before_id), do: {:error, :bad_request}
end
