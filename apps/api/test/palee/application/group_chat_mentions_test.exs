defmodule Palee.Application.GroupChatMentionsTest do
  @moduledoc """
  ADR-1040 in group chats (more than two people): a tag tells its person,
  `@all` tells everyone else in the chat, a 1:1 chat stores no mentions and
  the chat preview reads tags as names.
  """

  use Palee.DataCase, async: false

  import Palee.AnalyticsHelpers
  import Palee.TestFixtures
  import Ecto.Query

  alias Palee.Application.{GetOrCreateMessagingThread, SendMessage}
  alias Palee.{Messaging, Organizations, Repo}
  alias Palee.Notifications.Notification
  alias Palee.Scheduling.{Booking, ScheduledClass}
  alias Palee.Infrastructure.Tenancy.RepoContext

  defp send!(user, organization, thread, body) do
    {:ok, context} = Organizations.resolve_tenant_context(user, organization.slug)

    Messaging.with_tenant_context(context, fn ->
      SendMessage.call(user, %{
        thread_id: thread.id,
        sender_id: user.id,
        body: body,
        message_type: :chat
      })
    end)
  end

  defp mentioned(user) do
    Palee.Infrastructure.Tenancy.RepoContext.run(%{user_id: user.id}, fn ->
      Repo.all(
        from(n in Notification,
          where: n.user_id == ^user.id and n.type == :mentioned and is_nil(n.deleted_at)
        )
      )
    end)
  end

  setup do
    {organization, owner, _context} = organization_fixture()
    {member, member_context} = member_context(organization)
    {third, _third_context} = member_context(organization)

    {:ok, thread} =
      Messaging.with_tenant_context(member_context, fn ->
        GetOrCreateMessagingThread.call(member_context, member, %{
          context_type: :direct,
          participant_id: owner.id
        })
      end)

    %{organization: organization, owner: owner, member: member, third: third, thread: thread}
  end

  test "a 1:1 chat keeps no mentions", c do
    assert {:ok, _message} = send!(c.member, c.organization, c.thread, "@[u:#{c.owner.id}] hi")
    assert mentioned(c.owner) == []
  end

  test "in a group chat a tag tells its person and @all tells everyone else", c do
    {:ok, owner_context} = Organizations.resolve_tenant_context(c.owner, c.organization.slug)

    {:ok, _} =
      Messaging.with_tenant_context(owner_context, fn ->
        Messaging.add_participant(c.thread.id, c.third.id)
      end)

    assert {:ok, message} =
             send!(c.member, c.organization, c.thread, "Πάμε @[u:#{c.third.id}]!")

    assert [notification] = mentioned(c.third)
    assert notification.payload["url"] == "/messages?thread=#{c.thread.id}"
    assert notification.payload["source_id"] == message.id
    assert mentioned(c.owner) == []

    assert {:ok, _all} = send!(c.owner, c.organization, c.thread, "@[all] αύριο 7")
    assert length(mentioned(c.member)) == 1
    assert length(mentioned(c.third)) == 2
  end

  defp class_with(organization, people) do
    RepoContext.run(%{organization_id: organization.id}, fn ->
      class_type = class_type_fixture(%{tenant_context: %{organization_id: organization.id}})

      slot =
        Repo.insert!(%ScheduledClass{
          organization_id: organization.id,
          class_type_id: class_type.id,
          name: "18:00 WOD",
          scheduled_at: DateTime.utc_now() |> DateTime.add(3600) |> DateTime.truncate(:second),
          capacity: 10
        })

      for person <- people do
        Repo.insert!(%Booking{
          organization_id: organization.id,
          scheduled_class_id: slot.id,
          user_id: person.id,
          status: :approved
        })
      end

      slot
    end)
  end

  test "@class reaches the class's people and only someone in it may write it", c do
    {:ok, owner_context} = Organizations.resolve_tenant_context(c.owner, c.organization.slug)

    {:ok, _} =
      Messaging.with_tenant_context(owner_context, fn ->
        Messaging.add_participant(c.thread.id, c.third.id)
      end)

    {booked, _context} = member_context(c.organization)
    slot = class_with(c.organization, [c.member, booked])
    tag = "@[class:#{slot.id}]"

    assert {:error, :mention_special_not_allowed} =
             send!(c.third, c.organization, c.thread, "#{tag} ποιος έρχεται;")

    assert {:ok, %{classes: [offered]}} =
             Palee.Application.Mentions.suggest(%{user_id: c.member.id}, "",
               kind: "group_message",
               organization_slug: c.organization.slug
             )

    assert offered.token == tag
    assert offered.local_time =~ ~r/^\d\d:\d\d$/

    assert {:ok, %{classes: []}} =
             Palee.Application.Mentions.suggest(%{user_id: c.third.id}, "",
               kind: "group_message",
               organization_slug: c.organization.slug
             )

    assert {:ok, _message} = send!(c.member, c.organization, c.thread, "#{tag} φέρτε σχοινιά")
    assert [_] = mentioned(booked)
    assert mentioned(c.third) == []

    # The owner, staff of the box, may speak to any of its classes.
    assert {:ok, _message} = send!(c.owner, c.organization, c.thread, "#{tag} αλλαγή ώρας")
    assert length(mentioned(c.member)) == 1
  end

  test "@coaches reaches the box's coaches", c do
    {coach, _context} = member_context(c.organization, :coach)

    {:ok, owner_context} = Organizations.resolve_tenant_context(c.owner, c.organization.slug)

    {:ok, _} =
      Messaging.with_tenant_context(owner_context, fn ->
        Messaging.add_participant(c.thread.id, c.third.id)
      end)

    assert {:ok, _message} = send!(c.member, c.organization, c.thread, "@[coaches] scaling;")
    assert [_] = mentioned(coach)
    assert mentioned(c.third) == []
  end
end
