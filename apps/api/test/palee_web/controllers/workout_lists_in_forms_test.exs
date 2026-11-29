defmodule PaleeWeb.WorkoutListsInFormsTest do
  @moduledoc """
  ADR-847: several WODs from the class form and in the day WOD; classes that
  inherit the day take the whole list.
  """

  use PaleeWeb.ConnCase, async: false
  use Oban.Testing, repo: Palee.Repo

  import Palee.TestFixtures

  alias Palee.{Organizations, Repo, Scheduling}
  alias Palee.Scheduling.Booking
  alias Palee.Scheduling.Domain.ClassWorkouts

  setup do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    admin = admin_fixture(%{nickname: "wodlist_admin"})
    member = user_fixture(%{nickname: "wodlist_member"})
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(admin, :owner)
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member)

    %{
      organization: organization,
      admin: admin,
      member: member,
      fran: workout_fixture(admin, %{title: "Fran"}),
      grace: workout_fixture(admin, %{title: "Grace"}),
      helen: workout_fixture(admin, %{title: "Helen"}),
      crossfit: class_type_fixture(%{name: "CrossFit"})
    }
  end

  defp path(suffix), do: "/api/org/#{Organizations.legacy_organization_slug()}#{suffix}"

  defp json_conn(conn, user),
    do: conn |> put_bearer_token(user) |> put_req_header("content-type", "application/json")

  defp zone(ctx), do: Organizations.organization_timezone(ctx.organization.id)

  defp day(ctx), do: Date.add(Organizations.local_today(ctx.organization.id), 2)

  defp at(ctx, time) do
    ctx |> day() |> DateTime.new!(time, zone(ctx)) |> DateTime.shift_zone!("Etc/UTC")
  end

  defp class_body(ctx, attrs) do
    Map.merge(
      %{
        class_type_id: ctx.crossfit.id,
        name: "CrossFit class",
        scheduled_at: at(ctx, ~T[18:00:00]),
        capacity: 10,
        auto_approve: true,
        booking_timeout_minutes: 30
      },
      attrs
    )
  end

  defp create_class(conn, ctx, attrs \\ %{}) do
    conn
    |> json_conn(ctx.admin)
    |> post(path("/admin/schedule/slots"), Jason.encode!(class_body(ctx, attrs)))
  end

  defp update_class(conn, ctx, id, attrs) do
    conn
    |> json_conn(ctx.admin)
    |> patch(path("/admin/schedule/slots/#{id}"), Jason.encode!(class_body(ctx, attrs)))
  end

  defp set_day(conn, ctx, workout, attrs) do
    conn
    |> json_conn(ctx.admin)
    |> put(
      path("/admin/schedule/day-workouts"),
      Jason.encode!(Map.merge(%{date: day(ctx), master_workout_id: workout.id}, attrs))
    )
  end

  defp tenant(ctx), do: %{organization_id: ctx.organization.id, location_scope: :all}

  defp slot(ctx, id), do: Scheduling.get_slot(tenant(ctx), id)

  defp titles(ctx, slot) do
    slot
    |> ClassWorkouts.ids()
    |> Enum.map(&Palee.Workouts.get_workout(tenant(ctx), &1).title)
  end

  describe "class form" do
    test "a new class takes every WOD of the form, in order", ctx do
      created =
        ctx.conn
        |> create_class(ctx, %{
          master_workout_id: ctx.fran.id,
          additional_workout_ids: [ctx.grace.id, ctx.helen.id]
        })
        |> json_response(201)
        |> Map.fetch!("slot")

      assert titles(ctx, slot(ctx, created["id"])) == ["Fran", "Grace", "Helen"]
    end

    test "editing reorders and removes WODs; leaving the list out keeps it", ctx do
      id =
        ctx.conn
        |> create_class(ctx, %{
          master_workout_id: ctx.fran.id,
          additional_workout_ids: [ctx.grace.id]
        })
        |> json_response(201)
        |> get_in(["slot", "id"])

      [first, second] = ClassWorkouts.ids(slot(ctx, id))

      # Grace first now (the form sends the class's own copies back).
      ctx.conn
      |> recycle()
      |> update_class(ctx, id, %{master_workout_id: second, additional_workout_ids: [first]})
      |> json_response(200)

      assert titles(ctx, slot(ctx, id)) == ["Grace", "Fran"]

      ctx.conn
      |> recycle()
      |> update_class(ctx, id, %{name: "Renamed", master_workout_id: second})
      |> json_response(200)

      assert titles(ctx, slot(ctx, id)) == ["Grace", "Fran"]

      ctx.conn
      |> recycle()
      |> update_class(ctx, id, %{master_workout_id: second, additional_workout_ids: []})
      |> json_response(200)

      assert titles(ctx, slot(ctx, id)) == ["Grace"]
    end

    test "extra WODs without a first one are refused and nothing is saved", ctx do
      assert ctx.conn
             |> create_class(ctx, %{
               master_workout_id: nil,
               additional_workout_ids: [ctx.grace.id]
             })
             |> json_response(422)

      assert Repo.aggregate(Palee.Scheduling.ScheduledClass, :count) == 0
    end
  end

  describe "day WOD" do
    test "classes of the day inherit every WOD of the day, and follow later changes", ctx do
      id = ctx.conn |> create_class(ctx) |> json_response(201) |> get_in(["slot", "id"])

      [rule] =
        ctx.conn
        |> recycle()
        |> set_day(ctx, ctx.fran, %{additional_workout_ids: [ctx.grace.id, ctx.helen.id]})
        |> json_response(200)
        |> Map.fetch!("day_workouts")

      assert length(rule["additional_workout_ids"]) == 2
      assert Enum.map(rule["workouts"], & &1["title"]) == ["Fran", "Grace", "Helen"]

      inherited = slot(ctx, id)
      assert inherited.day_workout_id == rule["id"]
      assert titles(ctx, inherited) == ["Fran", "Grace", "Helen"]

      # A class created later that day inherits the whole list too.
      later =
        ctx.conn
        |> recycle()
        |> create_class(ctx, %{scheduled_at: at(ctx, ~T[20:00:00])})
        |> json_response(201)
        |> get_in(["slot", "id"])

      assert titles(ctx, slot(ctx, later)) == ["Fran", "Grace", "Helen"]

      # Someone chose Helen; the day drops it: they go back to the box's choice.
      helen = inherited |> ClassWorkouts.ids() |> List.last()

      booking =
        Repo.insert!(%Booking{
          organization_id: ctx.organization.id,
          scheduled_class_id: id,
          user_id: ctx.member.id,
          status: :approved,
          chosen_workout_id: helen
        })

      ctx.conn
      |> recycle()
      |> set_day(ctx, ctx.fran, %{additional_workout_ids: [ctx.grace.id]})
      |> json_response(200)

      assert titles(ctx, slot(ctx, id)) == ["Fran", "Grace"]
      assert Repo.reload!(booking).chosen_workout_id == nil

      listed =
        ctx.conn
        |> recycle()
        |> put_bearer_token(ctx.admin)
        |> get(path("/schedule?start_date=#{Date.add(day(ctx), -1)}&days=3"))
        |> json_response(200)

      assert [%{"workouts" => [%{"title" => "Fran"}, %{"title" => "Grace"}]}] =
               listed["day_workouts"]
    end

    test "removing the day WOD clears the inherited list", ctx do
      id = ctx.conn |> create_class(ctx) |> json_response(201) |> get_in(["slot", "id"])

      [rule] =
        ctx.conn
        |> recycle()
        |> set_day(ctx, ctx.fran, %{additional_workout_ids: [ctx.grace.id]})
        |> json_response(200)
        |> Map.fetch!("day_workouts")

      ctx.conn
      |> recycle()
      |> put_bearer_token(ctx.admin)
      |> delete(path("/admin/schedule/day-workouts/#{rule["id"]}"))
      |> json_response(200)

      assert ClassWorkouts.ids(slot(ctx, id)) == []
    end

    test "a class's own list stays until the day replaces it on request", ctx do
      id =
        ctx.conn
        |> create_class(ctx, %{master_workout_id: ctx.helen.id})
        |> json_response(201)
        |> get_in(["slot", "id"])

      ctx.conn
      |> recycle()
      |> set_day(ctx, ctx.fran, %{additional_workout_ids: [ctx.grace.id]})
      |> json_response(200)

      assert titles(ctx, slot(ctx, id)) == ["Helen"]

      ctx.conn
      |> recycle()
      |> set_day(ctx, ctx.fran, %{additional_workout_ids: [ctx.grace.id], replace_own: true})
      |> json_response(200)

      assert titles(ctx, slot(ctx, id)) == ["Fran", "Grace"]
    end

    test "a repeated WOD is refused", ctx do
      assert ctx.conn
             |> set_day(ctx, ctx.fran, %{additional_workout_ids: [ctx.fran.id]})
             |> json_response(422)
    end
  end
end
