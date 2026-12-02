defmodule Palee.Application.GetWodArchive do
  @moduledoc """
  `GET /api/me/wod-archive` (ADR-920): the person's «Αρχείο WOD» across
  every box and coach they train with.

    * The WODs their coach put in their programme, at once, future ones
      too (ANR pick 6A).
    * The WODs of the classes they held a place in and did not lose
      (`WodReveal.archived?/2`): an upcoming class's WOD shows as locked
      with the moment it opens (pick 8), and a class the box cancelled for
      everyone keeps it (pick 11B). After a class with several WODs, only
      the one they did (pick 12B).

  Each item carries what the page's filters need (provider, class type,
  types, benchmark, done, PR, date) and the person's own arrangement:
  their folders, where they put each item, and what they hid. The content
  of a WOD comes from `/org/:slug/workouts/:id` at its provider (each
  provider carries its `slug`), which the same rule guards.
  """

  alias Palee.{Execution, Organizations, Pantheon, Scheduling, Workouts}
  alias Palee.Application.{AuthorizeWodAccess, ClassWodReveal, ListWorkoutExecutions}
  alias Palee.Workouts.Domain.WodArchiveItem
  alias Palee.Workouts.WodArchiveStore

  @past_days 730
  @future_days 365

  def call(%{user_id: user_id} = user_context, account, now \\ DateTime.utc_now()) do
    providers = Organizations.list_my_providers(user_context)
    {:ok, executions} = ListWorkoutExecutions.call(user_context, user_id)
    prs = Pantheon.with_user_context(user_context, fn -> Pantheon.list_records(user_id) end)
    done = done_index(executions)
    pr_days = pr_index(prs)

    items =
      providers
      |> Enum.flat_map(&provider_items(&1, account, user_id, now))
      |> Enum.map(&put_progress(&1, done, pr_days))

    arrangement = WodArchiveStore.arrangement(user_id)

    {:ok,
     %{
       items: Enum.sort_by(items, & &1.at, {:desc, DateTime}),
       providers: Enum.map(providers, &provider/1),
       folders: arrangement.folders,
       placements: arrangement.placements,
       hidden: Enum.map(arrangement.hidden, & &1.item_key)
     }}
  end

  defp provider_items(provider, account, user_id, now) do
    case Organizations.resolve_tenant_context_by_id(account, provider.organization_id) do
      {:ok, context} -> items_at(context, provider, user_id, now)
      _gone -> []
    end
  end

  defp items_at(context, provider, user_id, now) do
    open_access? = AuthorizeWodAccess.allowed?(context, user_id)
    today = Organizations.local_date(context, now)

    assignments =
      Workouts.list_assigned_workouts_for_athlete(
        context,
        user_id,
        Date.add(today, -@past_days),
        Date.add(today, @future_days)
      )

    {versions, programme} = Enum.split_with(assignments, &is_binary(&1.source_slot_id))
    own_by_class = Enum.group_by(versions, & &1.source_slot_id, & &1.master_workout_id)

    classes =
      context
      |> ClassWodReveal.archive(user_id, Scheduling.member_wod_classes(context, user_id), now)
      |> Enum.filter(fn {_class, _state, archived?} -> archived? end)

    class_rows =
      Enum.flat_map(classes, fn {class, state, _archived?} ->
        class.workout_ids
        |> WodArchiveItem.class_workouts(
          Map.get(own_by_class, class.id, []),
          class.chosen_workout_id,
          WodArchiveItem.over?(class, now)
        )
        |> Enum.map(&{class, state, &1})
      end)

    summaries =
      context
      |> Workouts.workout_summaries_by_ids(
        Enum.map(class_rows, &elem(&1, 2)) ++ Enum.map(programme, & &1.master_workout_id)
      )
      |> Map.new(&{&1.id, &1})

    class_items =
      Enum.flat_map(class_rows, fn {class, state, workout_id} ->
        summaries
        |> Map.get(workout_id)
        |> List.wrap()
        |> Enum.map(&class_item(&1, class, state, provider, open_access?))
      end)

    programme_items =
      Enum.flat_map(programme, fn assignment ->
        summaries
        |> Map.get(assignment.master_workout_id)
        |> List.wrap()
        |> Enum.map(&assigned_item(&1, assignment, context, provider, open_access?))
      end)

    class_items ++ programme_items
  end

  defp class_item(workout, class, state, provider, open_access?) do
    workout
    |> base(provider)
    |> Map.merge(%{
      key: WodArchiveItem.class_key(class.id, workout.id),
      kind: "class",
      at: class.scheduled_at,
      class: %{
        id: class.id,
        name: class.name,
        class_type_id: class.class_type_id,
        class_type_name: class.class_type_name,
        cancelled: not is_nil(class.cancelled_at)
      },
      reveal: reveal(state, open_access?)
    })
  end

  defp assigned_item(workout, assignment, context, provider, open_access?) do
    {:ok, date} = Date.from_iso8601(assignment.scheduled_for)

    workout
    |> base(provider)
    |> Map.merge(%{
      key: WodArchiveItem.assigned_key(assignment.id),
      kind: "assigned",
      at: start_of_day(context, date),
      assignment_id: assignment.id,
      class: nil,
      reveal: reveal(:open, open_access?)
    })
  end

  defp base(workout, provider) do
    benchmark =
      %{title: workout.title, type: workout.type, tags: workout.tags || []}
      |> Execution.workout_identity()
      |> then(&(&1 && Execution.identity_benchmark(&1)))

    %{
      workout: %{
        id: workout.id,
        title: workout.title,
        type: workout.type && to_string(workout.type),
        types: Enum.map(workout.types || [], &to_string/1),
        families: workout.families || [],
        icon: workout.icon
      },
      benchmark: benchmark,
      provider_id: provider.organization_id
    }
  end

  # ADR-551 first: a member whose access closed sees no content anywhere.
  defp reveal(_state, false), do: %{state: "locked", opens_at: nil, reason: "access"}
  defp reveal(state, true), do: state |> ClassWodReveal.payload() |> Map.put(:reason, nil)

  defp start_of_day(context, date) do
    zone = Organizations.organization_timezone(context.organization_id)

    case DateTime.new(date, ~T[00:00:00], zone) do
      {:ok, at} -> DateTime.shift_zone!(at, "Etc/UTC")
      {:ambiguous, first, _second} -> DateTime.shift_zone!(first, "Etc/UTC")
      {:gap, _before, after_gap} -> DateTime.shift_zone!(after_gap, "Etc/UTC")
      _other -> DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    end
  end

  # Done: a completed workout of the same WOD at the same provider, from the
  # item's day on (the programme's own executions point at their assignment).
  defp put_progress(item, done, pr_days) do
    completions = Map.get(done, {item.provider_id, item.workout.id}, [])
    from = DateTime.to_date(item.at)

    completed =
      Enum.filter(completions, fn {reference, on} ->
        reference == Map.get(item, :assignment_id) or Date.compare(on, from) != :lt
      end)

    Map.merge(item, %{
      done: completed != [],
      pr: Enum.any?(completed, fn {_reference, on} -> MapSet.member?(pr_days, on) end)
    })
    |> Map.delete(:assignment_id)
  end

  defp done_index(executions) do
    executions
    |> Enum.filter(
      &((to_string(&1.status) == "completed" and Map.get(&1, :completed_at_utc)) &&
          is_binary(Map.get(&1, :master_workout_id)))
    )
    |> Enum.group_by(
      &{&1.organization_id, &1.master_workout_id},
      &{Map.get(&1, :source_reference_id), DateTime.to_date(&1.completed_at_utc)}
    )
  end

  # A PR is credited to a workout done on the day the record was beaten.
  defp pr_index(prs) do
    prs
    |> Enum.flat_map(fn pr ->
      case Date.from_iso8601(to_string(pr.beaten_on)) do
        {:ok, date} -> [date]
        _other -> []
      end
    end)
    |> MapSet.new()
  end

  # `slug` lets the page read a WOD's content at its own provider
  # (`/org/:slug/workouts/:id`), whichever box the person has selected.
  defp provider(provider),
    do:
      Map.take(provider, [
        :organization_id,
        :slug,
        :name,
        :kind,
        :logo_url,
        :primary_color,
        :former
      ])
end
