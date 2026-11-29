defmodule Palee.Notifications.Domain.NotificationPeople do
  @moduledoc """
  Who a notification is about (ANR 2026-11-29): the person the inbox shows
  with their photo and person card, such as the follower, the member who
  booked or asked for a package, the author of a message.

  Read from the payload by key, in order, so a new notification type that
  names its person with one of these keys gets a photo without a change
  here. The recipient is never their own subject (a booking approved for
  me names me as `user_id`). Notifications about nobody (a missing WOD, a
  shop order) answer `[]` and keep their quiet icon.

  A stack shows up to `max_people/0` different people, newest first.

  Pure.
  """

  @person_keys ~w(follower_id author_id sender_id person_id buddy_id client_user_id member_user_id user_id)
  @max_people 3

  def max_people, do: @max_people

  @doc "The person a payload is about, as a list of at most one id."
  def ids(payload, recipient_id) when is_map(payload) do
    Enum.find_value(@person_keys, [], fn key ->
      case Map.get(payload, key) || Map.get(payload, String.to_atom(key)) do
        id when is_binary(id) and id != recipient_id and id != "" -> [id]
        _other -> nil
      end
    end)
  end

  def ids(_payload, _recipient_id), do: []

  @doc "The different people of a stack's payloads (newest first), at most `max_people/0`."
  def stack_ids(payloads, recipient_id) do
    payloads
    |> Enum.flat_map(&ids(&1, recipient_id))
    |> Enum.uniq()
    |> Enum.take(@max_people)
  end
end
