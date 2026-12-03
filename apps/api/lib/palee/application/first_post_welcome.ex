defmodule Palee.Application.FirstPostWelcome do
  @moduledoc """
  ADR-1000 (ANR pick 2026-12-03): nobody's first post goes unanswered. When
  a person's very first post (club or profile) is up, up to 20 of their
  followers and, for a club post, the box's coaches get «Πρώτη ανάρτηση:
  <όνομα>. Πες ένα γεια!». Later posts send nothing.
  """

  alias Palee.{Community, Notifications, Organizations}
  alias Palee.Identity.UserStore
  alias Palee.Journal.{NudgeScheduler, NudgeStore}

  @followers 20

  @doc "Queues the welcome after a post is created; harmless for any later post."
  def enqueue(author_id, post_id, organization_id \\ nil),
    do: NudgeScheduler.schedule_first_post_welcome(author_id, post_id, organization_id)

  def call(author_id, post_id, organization_id) do
    with true <- first_post?(author_id),
         %{} = author <- UserStore.get_by_id(author_id) do
      recipients =
        (followers(author_id) ++ coaches(organization_id))
        |> Enum.uniq()
        |> Enum.reject(&(&1 == author_id))

      Enum.each(recipients, fn user_id ->
        Notifications.dispatch_event(:community_first_post, %{
          user_id: user_id,
          author_id: author_id,
          person_nickname: author.nickname,
          post_id: post_id,
          dedupe_key: "community_first_post:#{author_id}:#{user_id}",
          url: "/people/#{author_id}"
        })
      end)

      :ok
    else
      _not_first -> :ok
    end
  end

  defp first_post?(author_id),
    do: NudgeStore.as_user(author_id, fn -> NudgeStore.post_count() end) == 1

  defp followers(author_id) do
    %{user_id: author_id}
    |> Community.list_incoming_follows("user", author_id, "active", %{limit: @followers})
    |> Enum.map(& &1.user_id)
  end

  defp coaches(organization_id) when is_binary(organization_id) do
    organization_id
    |> Organizations.list_staff()
    |> Enum.filter(fn staff -> "coach" in Enum.map(staff.roles || [staff.role], &to_string/1) end)
    |> Enum.map(& &1.user_id)
  end

  defp coaches(_organization_id), do: []
end
