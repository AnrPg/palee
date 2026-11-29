defmodule Palee.Application.GetNotifications do
  @moduledoc """
  The inbox page. Each notification about a person carries `people`
  (ANR 2026-11-29): who it is about, with their current name and photo, so
  the bell shows the photo (a stack up to three) and the person card. The
  names and photos are read now, never the ones kept when it was written.
  """

  alias Palee.{Identity, Notifications}

  def call(user_id, params \\ %{}) do
    with {:ok, page} <- Notifications.list_inbox(user_id, params) do
      {:ok, Map.update!(page, :notifications, &with_people(user_id, &1))}
    end
  end

  defp with_people(_user_id, []), do: []

  defp with_people(user_id, notifications) do
    subjects = Notifications.subject_ids(user_id, notifications)

    people =
      subjects
      |> Map.values()
      |> List.flatten()
      |> Enum.uniq()
      |> Identity.list_by_ids()
      |> Map.new(
        &{&1.id, %{id: &1.id, nickname: &1.nickname, avatar_url: Map.get(&1, :avatar_url)}}
      )

    Enum.map(notifications, fn notification ->
      found =
        subjects
        |> Map.get(notification.id, [])
        |> Enum.map(&Map.get(people, &1))
        |> Enum.reject(&is_nil/1)

      Map.put(notification, :people, found)
    end)
  end
end
