defmodule Palee.Application.ListMessagingThreads do
  @moduledoc """
  The gym's threads a reader takes part in. ADR-282: someone in the box's
  inbox reads every box thread (they get a row on the way), and box threads
  they may no longer read drop out. The person's own thread with the box
  is read from `BoxConversation` (Μηνύματα › Box), so it is left out here.
  Box threads carry `box_person` (newcomer, blocked) for the inbox rows.
  Training (assignment) threads carry `assignment_people` - the coach who
  assigned it and its athletes - so each side sees who the chat is with.
  """

  alias Palee.Application.BoxInbox
  alias Palee.{Identity, Messaging, Workouts}

  def call(context, user_id, context_type) do
    lens = BoxInbox.lens(context)
    BoxInbox.join_inbox(lens, user_id)

    threads =
      user_id
      |> Messaging.list_threads_for_user(context_type)
      |> Enum.filter(&BoxInbox.visible?(&1, user_id, lens))
      |> Enum.reject(&(&1.context_type == :box and &1.context_id == user_id))

    assignments = assignment_people(context, threads)

    people =
      threads
      |> Enum.flat_map(fn thread -> Enum.map(thread.participants || [], & &1.user_id) end)
      |> Enum.concat(
        Enum.flat_map(Map.values(assignments), &[&1.assigned_by_user_id | &1.athlete_ids])
      )
      |> Enum.concat(for(%{context_type: :assignment, created_by_id: id} <- threads, do: id))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Identity.list_by_ids()
      |> Map.new(&{&1.id, &1})

    nicknames = Map.new(people, fn {id, person} -> {id, person.nickname} end)
    flags = box_flags(context, threads)

    Enum.map(threads, fn thread ->
      participants =
        Enum.map(thread.participants || [], fn participant ->
          participant
          |> Map.from_struct()
          |> Map.put(:nickname, Map.get(nicknames, participant.user_id))
        end)

      thread
      |> Map.put(:participants, participants)
      |> Map.put(:box_person, if(thread.context_type == :box, do: flags[thread.context_id]))
      |> Map.put(:assignment_people, named_people(assignments, thread, people))
    end)
  end

  defp assignment_people(%{organization_id: organization_id} = context, threads)
       when is_binary(organization_id) do
    case for(%{context_type: :assignment, context_id: id} <- threads, do: id) do
      [] -> %{}
      ids -> Workouts.assignment_people(context, Enum.uniq(ids))
    end
  end

  defp assignment_people(_context, _threads), do: %{}

  defp named_people(assignments, %{context_type: :assignment, context_id: id} = thread, people) do
    case Map.get(assignments, id) do
      nil ->
        nil

      %{assigned_by_user_id: assigned_by, athlete_ids: athlete_ids} ->
        # Older assignments did not record who assigned them; the coach who
        # opened the chat stands in.
        coach_id =
          assigned_by || unless(thread.created_by_id in athlete_ids, do: thread.created_by_id)

        %{
          coach: coach_id && person(people, coach_id),
          athletes: athlete_ids |> Enum.map(&person(people, &1)) |> Enum.reject(&is_nil/1)
        }
    end
  end

  defp named_people(_assignments, _thread, _people), do: nil

  defp person(people, id) do
    case Map.get(people, id) do
      nil -> nil
      user -> %{id: user.id, nickname: user.nickname, avatar_url: Map.get(user, :avatar_url)}
    end
  end

  defp box_flags(%{organization_id: organization_id}, threads) when is_binary(organization_id) do
    person_ids = for %{context_type: :box, context_id: id} <- threads, do: id
    BoxInbox.flags(organization_id, person_ids)
  end

  defp box_flags(_context, _threads), do: %{}
end
