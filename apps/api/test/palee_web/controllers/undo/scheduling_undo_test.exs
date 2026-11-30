defmodule PaleeWeb.Undo.SchedulingUndoTest do
  @moduledoc """
  ADR-860: undo and redo in the schedule, through the screens' own routes:
  class state (with the held cancel notice), edits, creates and deletes,
  WODs, class types, day WODs, trial settings and appointment slots.
  """

  use PaleeWeb.ConnCase, async: false
  use Oban.Testing, repo: Palee.Repo

  import Ecto.Query, only: [from: 2]
  import Palee.TestFixtures

  alias Palee.{Notifications, Organizations, Repo, Scheduling, Trials}

  setup %{conn: conn} do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    owner_user = admin_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(owner_user, :owner)
    other_user = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(other_user, :admin)
    slug = Organizations.legacy_organization_slug()
    {:ok, context} = Organizations.resolve_tenant_context(owner_user, slug)

    %{
      owner: put_bearer_token(conn, owner_user),
      owner_user: owner_user,
      other: put_bearer_token(build_conn(), other_user),
      other_user: other_user,
      context: context,
      organization: organization,
      admin: "/api/org/#{slug}/admin",
      staff: "/api/org/#{slug}/staff",
      class_type: class_type_fixture(%{name: "CrossFit"})
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp offered(conn) do
    [value] = get_resp_header(conn, "x-palee-undo")
    value |> URI.decode() |> Jason.decode!()
  end

  defp undo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(status)

  defp redo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(status)

  defp tomorrow_at(hour) do
    Date.utc_today()
    |> Date.add(2)
    |> DateTime.new!(Time.new!(hour, 0, 0))
    |> DateTime.to_iso8601()
  end

  defp create_class(ctx, attrs \\ %{}) do
    body =
      Map.merge(
        %{
          master_workout_id: workout_fixture(ctx.owner_user).id,
          class_type_id: ctx.class_type.id,
          name: "Morning WOD",
          scheduled_at: tomorrow_at(7),
          duration_minutes: 60,
          capacity: 10,
          auto_approve: true,
          booking_timeout_minutes: 30
        },
        attrs
      )

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/schedule/slots", body)
    {conn, json_response(conn, 201)["slot"]}
  end

  defp edit(ctx, attrs) do
    Map.merge(
      %{
        class_type_id: ctx.class_type.id,
        scheduled_at: tomorrow_at(7),
        auto_approve: true,
        booking_timeout_minutes: 30
      },
      attrs
    )
  end

  defp slot(ctx, id), do: Scheduling.get_slot(ctx.context, id)

  defp member_booking(ctx, slot_id) do
    member = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member, :member)

    {:ok, _booking} =
      Scheduling.submit_auto_approved_booking_with(ctx.context, member.id, slot_id, %{})

    member
  end

  defp change(ctx, conn, id, body),
    do: send_json(conn, :post, "#{ctx.admin}/schedule/slots/#{id}/state", body)

  defp cancelled_notices(member),
    do: member.id |> Notifications.list_for_user() |> Enum.filter(&(&1.type == "class_cancelled"))

  describe "class state" do
    test "pause, undo, redo; someone else's resume refuses the undo", ctx do
      {_conn, class} = create_class(ctx)

      conn = change(ctx, ctx.owner, class["id"], %{action: "pause"})
      assert json_response(conn, 200)
      assert %{"action" => "class.state_change", "label" => "Morning WOD"} = offered(conn)

      undo(ctx)
      assert is_nil(slot(ctx, class["id"]).paused_at)
      redo(ctx)
      assert slot(ctx, class["id"]).paused_at

      undo(ctx)
      change(ctx, ctx.owner, class["id"], %{action: "pause"}) |> json_response(200)
      change(ctx, ctx.other, class["id"], %{action: "resume"}) |> json_response(200)

      assert %{"code" => "undo_conflict", "details" => %{"by_user_id" => by}} = undo(ctx, 409)
      assert by == ctx.other_user.id
    end

    test "a cancel holds its notice: an undo inside the hold reaches nobody", ctx do
      {_conn, class} = create_class(ctx)
      member = member_booking(ctx, class["id"])

      conn = change(ctx, ctx.owner, class["id"], %{action: "cancel", reason: "Water leak"})
      assert %{"released_count" => 1} = json_response(conn, 200)
      assert %{"notice" => true} = offered(conn)
      # Held: nobody heard yet.
      assert cancelled_notices(member) == []
      assert slot(ctx, class["id"]).bookings == []

      undo(ctx)
      restored = slot(ctx, class["id"])
      assert is_nil(restored.cancelled_at)
      assert [%{user_id: user_id, status: :approved}] = restored.bookings
      assert user_id == member.id

      # The held job finds the class back and tells nobody.
      assert %{success: 1} = Oban.drain_queue(queue: :notifications, with_scheduled: true)
      assert cancelled_notices(member) == []

      # Redo cancels again; once the hold passes the member hears it once.
      redo(ctx)
      cancelled = slot(ctx, class["id"])
      assert %{cancelled_at: %DateTime{}, cancel_reason: "Water leak"} = cancelled
      assert cancelled.bookings == []
      Oban.drain_queue(queue: :notifications, with_scheduled: true)
      assert [_one] = cancelled_notices(member)
    end

    test "after the hold the undo tells each member the class is on again, once", ctx do
      {_conn, class} = create_class(ctx)
      member = member_booking(ctx, class["id"])
      change(ctx, ctx.owner, class["id"], %{action: "cancel"}) |> json_response(200)
      Oban.drain_queue(queue: :notifications, with_scheduled: true)
      assert [_cancelled] = cancelled_notices(member)

      age_last_entry(ctx)
      assert %{"code" => "notice_confirm_required"} = undo(ctx, 409)

      ctx.owner
      |> send_json(:post, "#{ctx.staff}/undo", %{confirm_notice: true})
      |> json_response(200)

      assert [%{status: :approved}] = slot(ctx, class["id"]).bookings

      assert [%{type: "class_restored"}] =
               member.id
               |> Notifications.list_for_user()
               |> Enum.filter(&(&1.type == "class_restored"))
    end

    test "the undo gives the released places back before the waitlist moves", ctx do
      {_conn, class} = create_class(ctx, %{capacity: 1})
      member = member_booking(ctx, class["id"])
      change(ctx, ctx.owner, class["id"], %{action: "cancel"}) |> json_response(200)

      # Someone is put on the cancelled class's waitlist meanwhile.
      waiting = user_fixture()
      {:ok, _} = Organizations.ensure_legacy_membership_for_migration(waiting, :member)

      Repo.insert!(%Palee.Scheduling.Booking{
        organization_id: ctx.organization.id,
        scheduled_class_id: class["id"],
        user_id: waiting.id,
        status: :waitlisted,
        waitlisted_at: DateTime.utc_now()
      })

      undo(ctx)
      statuses = Map.new(slot(ctx, class["id"]).bookings, &{&1.user_id, &1.status})
      assert statuses[member.id] == :approved
      assert statuses[waiting.id] == :waitlisted
    end

    test "after the hold, only members who got the cancel notice hear it is back", ctx do
      {_conn, class} = create_class(ctx)
      member = member_booking(ctx, class["id"])
      change(ctx, ctx.owner, class["id"], %{action: "cancel"}) |> json_response(200)

      # The hold is over but the held job has not run: nobody heard.
      age_last_entry(ctx)

      ctx.owner
      |> send_json(:post, "#{ctx.staff}/undo", %{confirm_notice: true})
      |> json_response(200)

      assert [%{status: :approved}] = slot(ctx, class["id"]).bookings
      Oban.drain_queue(queue: :notifications, with_scheduled: true)

      assert member.id
             |> Notifications.list_for_user()
             |> Enum.filter(&(&1.type in ["class_cancelled", "class_restored"])) == []
    end

    test "members' class variants: kept by an undo inside the hold, refuse one after", ctx do
      {_conn, class} = create_class(ctx)
      member = member_booking(ctx, class["id"])
      entitle(ctx, member)
      assert {:ok, %{mode: "class_variant"}} = class_variant(ctx, member, class)

      change(ctx, ctx.owner, class["id"], %{action: "cancel"}) |> json_response(200)
      undo(ctx)
      assert [_kept] = Palee.Workouts.list_class_variants(ctx.context, [class["id"]], nil)

      redo(ctx)
      # The cancel is announced: the variants go with it.
      Oban.drain_queue(queue: :notifications, with_scheduled: true)
      assert Palee.Workouts.list_class_variants(ctx.context, [class["id"]], nil) == []
      age_last_entry(ctx)

      assert %{"code" => "undo_refused"} =
               ctx.owner
               |> send_json(:post, "#{ctx.staff}/undo", %{confirm_notice: true})
               |> json_response(409)

      assert %{cancelled_at: %DateTime{}, bookings: []} = slot(ctx, class["id"])
    end

    test "a place that cannot come back keeps the class cancelled", ctx do
      {_conn, class} = create_class(ctx, %{capacity: 2})
      _first = member_booking(ctx, class["id"])
      _second = member_booking(ctx, class["id"])
      change(ctx, ctx.owner, class["id"], %{action: "cancel"}) |> json_response(200)

      # Only one place is left by the time of the undo.
      Repo.update_all(
        from(slot in Palee.Scheduling.ScheduledClass, where: slot.id == ^class["id"]),
        set: [capacity: 1]
      )

      assert %{"code" => "undo_conflict"} = undo(ctx, 409)
      assert %{cancelled_at: %DateTime{}, bookings: []} = slot(ctx, class["id"])
    end

    test "the held notice goes out once, however often the job runs", ctx do
      {_conn, class} = create_class(ctx)
      member = member_booking(ctx, class["id"])
      change(ctx, ctx.owner, class["id"], %{action: "cancel"}) |> json_response(200)

      [job] = all_enqueued(worker: Palee.Workers.ClassCancelNoticeJob)
      classes = job.args["classes"]
      Palee.Application.ClassCancelNotices.deliver(ctx.context, classes)
      Palee.Application.ClassCancelNotices.deliver(ctx.context, classes)

      assert [_one] = cancelled_notices(member)
    end

    test "a cancel that released a waitlist place is not offered", ctx do
      {_conn, class} = create_class(ctx, %{capacity: 1})
      _member = member_booking(ctx, class["id"])
      waiting = user_fixture()
      {:ok, _} = Organizations.ensure_legacy_membership_for_migration(waiting, :member)
      {:ok, _} = Palee.Application.JoinClassWaitlist.call(ctx.context, waiting, class["id"])

      conn = change(ctx, ctx.owner, class["id"], %{action: "cancel"})
      assert json_response(conn, 200)
      assert get_resp_header(conn, "x-palee-undo") == []
    end

    test "restore is undone by cancelling again while nobody booked", ctx do
      {_conn, class} = create_class(ctx)

      change(ctx, ctx.owner, class["id"], %{action: "cancel", reason: "Storm"})
      |> json_response(200)

      change(ctx, ctx.owner, class["id"], %{action: "restore"}) |> json_response(200)

      undo(ctx)
      assert %{cancel_reason: "Storm", cancelled_at: %DateTime{}} = slot(ctx, class["id"])
      redo(ctx)
      assert is_nil(slot(ctx, class["id"]).cancelled_at)
    end
  end

  describe "class edits" do
    test "an undo stored before the fingerprints (ids only) still removes the class", ctx do
      {_conn, class} = create_class(ctx, %{name: "Old row"})

      assert {:ok, _} =
               Palee.Application.UndoOperations.run(
                 "class.remove",
                 %{"ids" => [class["id"]]},
                 ctx.context
               )

      assert list_named(ctx, "Old row") == []
    end

    test "an edit comes back; someone else's edit refuses the undo", ctx do
      {_conn, class} = create_class(ctx)
      path = "#{ctx.admin}/schedule/slots/#{class["id"]}"

      conn = send_json(ctx.owner, :patch, path, edit(ctx, %{name: "Evening WOD", capacity: 12}))
      assert json_response(conn, 200)
      assert %{"action" => "class.update", "label" => "Evening WOD"} = offered(conn)

      undo(ctx)
      assert %{name: "Morning WOD", capacity: 10} = slot(ctx, class["id"])
      redo(ctx)
      assert %{name: "Evening WOD", capacity: 12} = slot(ctx, class["id"])

      send_json(ctx.other, :patch, path, edit(ctx, %{name: "Noon WOD", capacity: 12}))
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = undo(ctx, 409)
      assert %{name: "Noon WOD"} = slot(ctx, class["id"])
    end

    test "a class created goes again; redo creates it again", ctx do
      {conn, class} = create_class(ctx)
      assert %{"action" => "class.create"} = offered(conn)

      undo(ctx)
      assert is_nil(slot(ctx, class["id"]))
      redo(ctx)

      assert [%{id: new_id}] = list_named(ctx, "Morning WOD")
      refute new_id == class["id"]
    end

    test "a class someone booked meanwhile is not deleted by the undo of its create", ctx do
      {_conn, class} = create_class(ctx)
      _member = member_booking(ctx, class["id"])

      assert %{"code" => "undo_conflict"} = undo(ctx, 409)
      assert slot(ctx, class["id"])
    end

    test "an edit that also changes the WODs gives one undo that restores it all", ctx do
      fran = workout_fixture(ctx.owner_user, %{title: "Fran"})
      grace = workout_fixture(ctx.owner_user, %{title: "Grace"})
      {_conn, class} = create_class(ctx, %{master_workout_id: fran.id})
      before = Palee.Scheduling.Domain.ClassWorkouts.ids(slot(ctx, class["id"]))
      path = "#{ctx.admin}/schedule/slots/#{class["id"]}"

      conn =
        send_json(
          ctx.owner,
          :patch,
          path,
          edit(ctx, %{
            name: "Two WODs",
            capacity: 10,
            master_workout_id: hd(before),
            additional_workout_ids: [grace.id]
          })
        )

      assert json_response(conn, 200)
      assert %{"action" => "class.update"} = offered(conn)
      assert [_first, _second] = Palee.Scheduling.Domain.ClassWorkouts.ids(slot(ctx, class["id"]))

      undo(ctx)
      restored = slot(ctx, class["id"])
      assert restored.name == "Morning WOD"
      assert Palee.Scheduling.Domain.ClassWorkouts.ids(restored) == before
      # The create before it is still there to undo: nothing was lost.
      assert %{"done" => %{"action" => "class.create"}} = undo(ctx)
      assert is_nil(slot(ctx, class["id"]))
    end

    test "a create with extra WODs gives one undo", ctx do
      grace = workout_fixture(ctx.owner_user, %{title: "Grace"})
      {conn, class} = create_class(ctx, %{additional_workout_ids: [grace.id]})
      assert %{"action" => "class.create"} = offered(conn)

      undo(ctx)
      assert is_nil(slot(ctx, class["id"]))
    end

    test "the undo of a create refuses a class someone edited since, and names them", ctx do
      {_conn, class} = create_class(ctx)
      path = "#{ctx.admin}/schedule/slots/#{class["id"]}"

      send_json(ctx.other, :patch, path, edit(ctx, %{name: "Renamed", capacity: 10}))
      |> json_response(200)

      assert %{"code" => "undo_conflict", "details" => %{"by_user_id" => by}} = undo(ctx, 409)
      assert by == ctx.other_user.id
      assert %{name: "Renamed"} = slot(ctx, class["id"])
    end

    test "the undo of a create over several branches removes all or none", ctx do
      {:ok, north} = Palee.Facility.create_location(ctx.context, %{name: "North"})
      {:ok, south} = Palee.Facility.create_location(ctx.context, %{name: "South"})
      {conn, _class} = create_class(ctx, %{location_ids: [north.id, south.id]})
      ids = conn |> json_response(201) |> Map.fetch!("slots") |> Enum.map(& &1["id"])
      _member = member_booking(ctx, List.last(ids))

      assert %{"code" => "undo_conflict"} = undo(ctx, 409)
      assert Enum.all?(ids, &slot(ctx, &1))
    end

    test "a deleted class comes back with the same content", ctx do
      {_conn, class} = create_class(ctx, %{name: "Lunch WOD"})
      conn = send_json(ctx.owner, :delete, "#{ctx.admin}/schedule/slots/#{class["id"]}")
      assert response(conn, 204)
      assert %{"action" => "class.delete"} = offered(conn)

      undo(ctx)
      assert [%{name: "Lunch WOD", capacity: 10} = back] = list_named(ctx, "Lunch WOD")
      assert DateTime.to_iso8601(back.scheduled_at) == tomorrow_at(7)

      redo(ctx)
      assert list_named(ctx, "Lunch WOD") == []
    end
  end

  describe "WODs of a class" do
    test "the class's WODs and «Τώρα» come back", ctx do
      fran = workout_fixture(ctx.owner_user, %{title: "Fran"})
      grace = workout_fixture(ctx.owner_user, %{title: "Grace"})
      {_conn, class} = create_class(ctx, %{master_workout_id: fran.id})
      first = slot(ctx, class["id"]).master_workout_id
      path = "#{ctx.admin}/schedule/slots/#{class["id"]}"

      conn = send_json(ctx.owner, :put, "#{path}/workouts", %{workout_ids: [first, grace.id]})
      assert json_response(conn, 200)
      assert %{"action" => "class.workouts_set"} = offered(conn)
      [_first, second] = Palee.Scheduling.Domain.ClassWorkouts.ids(slot(ctx, class["id"]))

      conn = send_json(ctx.owner, :put, "#{path}/live-workout", %{workout_id: second})
      assert json_response(conn, 200)
      assert %{"action" => "class.live_workout"} = offered(conn)

      undo(ctx)
      assert is_nil(slot(ctx, class["id"]).live_workout_id)
      undo(ctx)
      assert Palee.Scheduling.Domain.ClassWorkouts.ids(slot(ctx, class["id"])) == [first]
      redo(ctx)
      assert Palee.Scheduling.Domain.ClassWorkouts.ids(slot(ctx, class["id"])) == [first, second]
    end
  end

  describe "class types" do
    test "create, edit and delete come back", ctx do
      conn = send_json(ctx.owner, :post, "#{ctx.admin}/class-types", %{name: "Yoga"})
      %{"class_type" => %{"id" => id}} = json_response(conn, 201)
      assert %{"action" => "class_type.create"} = offered(conn)

      undo(ctx)
      assert is_nil(Scheduling.get_class_type(ctx.context, id))
      redo(ctx)
      assert %{name: "Yoga"} = Scheduling.get_class_type(ctx.context, id)

      send_json(ctx.owner, :patch, "#{ctx.admin}/class-types/#{id}", %{
        name: "Hot Yoga",
        sort_order: 3
      })
      |> json_response(200)

      undo(ctx)
      assert %{name: "Yoga"} = Scheduling.get_class_type(ctx.context, id)

      send_json(ctx.owner, :delete, "#{ctx.admin}/class-types/#{id}") |> json_response(200)
      assert is_nil(Scheduling.get_class_type(ctx.context, id))
      undo(ctx)
      assert %{name: "Yoga"} = Scheduling.get_class_type(ctx.context, id)
    end
  end

  describe "day WODs" do
    test "a day WOD set comes off and back; a removed one comes back", ctx do
      fran = workout_fixture(ctx.owner_user, %{title: "Fran"})
      date = Date.add(Organizations.local_today(ctx.organization.id), 2)
      body = %{date: date, master_workout_id: fran.id}

      conn = send_json(ctx.owner, :put, "#{ctx.admin}/schedule/day-workouts", body)
      assert %{"day_workouts" => [%{"id" => _id}]} = json_response(conn, 200)
      assert %{"action" => "day_workout.set"} = offered(conn)

      undo(ctx)
      assert Scheduling.DayWorkoutStore.list_rules(ctx.context, date, date) == []
      redo(ctx)
      assert [rule] = Scheduling.DayWorkoutStore.list_rules(ctx.context, date, date)

      conn = send_json(ctx.owner, :delete, "#{ctx.admin}/schedule/day-workouts/#{rule.id}")
      assert json_response(conn, 200)
      assert %{"action" => "day_workout.delete"} = offered(conn)
      undo(ctx)

      assert [%{master_workout_id: workout_id}] =
               Scheduling.DayWorkoutStore.list_rules(ctx.context, date, date)

      assert workout_id == rule.master_workout_id
    end
  end

  describe "trial settings" do
    test "the settings before come back", ctx do
      conn =
        send_json(ctx.owner, :put, "#{ctx.admin}/trial-policy", %{
          enabled: true,
          seats_per_class: 3
        })

      assert json_response(conn, 200)
      assert %{"action" => "trial_policy.update"} = offered(conn)

      undo(ctx)
      assert %{enabled: false, seats_per_class: 2} = Trials.policy(ctx.context)
      redo(ctx)
      assert %{enabled: true, seats_per_class: 3} = Trials.policy(ctx.context)
    end
  end

  describe "appointment slots" do
    test "a slot published goes again while nobody booked it", ctx do
      conn =
        send_json(ctx.owner, :post, "#{ctx.staff}/appointment-slots", %{
          kind: "pt_session",
          format: "one_to_one",
          starts_at: tomorrow_at(9),
          duration_minutes: 60
        })

      %{"slot" => %{"id" => id}} = json_response(conn, 201)
      assert %{"action" => "appointment.slot_create"} = offered(conn)

      undo(ctx)
      assert %{cancelled_at: %DateTime{}} = Palee.Appointments.get_slot(ctx.context, id)
      redo(ctx)

      assert Enum.any?(
               Palee.Appointments.list_slots(ctx.context, %{}),
               &(is_nil(&1.cancelled_at) and &1.id != id)
             )
    end
  end

  defp entitle(ctx, member) do
    {:ok, package} =
      Palee.Finance.create_package(ctx.context, %{
        code: "adr860-#{System.unique_integer([:positive])}",
        name: "Class only",
        family: "hybrid",
        billing_period: "monthly",
        params: %{
          "entitlement_version" => 1,
          "channels" => ["in_person"],
          "capabilities" => ["book_classes", "execute_class_workouts"],
          "allowances" => %{}
        }
      })

    {:ok, membership} =
      Palee.Finance.upsert_membership(ctx.context, member.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "admin_created"
      })

    {:ok, _subscription} =
      Palee.Finance.assign_package(ctx.context, membership.id, package.id, %{
        starts_on: Date.utc_today()
      })
  end

  defp class_variant(ctx, member, class) do
    {:ok, at, _offset} = DateTime.from_iso8601(class["scheduled_at"])

    Palee.Application.ProgramUserWorkout.call(ctx.context, ctx.owner_user, member.id, %{
      scheduled_for: at |> DateTime.to_date() |> Date.to_iso8601(),
      slot_id: class["id"],
      copy_source: true
    })
  end

  # The newest action happened before the hold: members heard of it.
  defp age_last_entry(ctx) do
    {:ok, %{undo: entry}} = Palee.Undo.state(ctx.context)
    held = DateTime.add(DateTime.utc_now(), -(Palee.Undo.hold_seconds() + 1), :second)

    Repo.update_all(
      from(e in Palee.Undo.Entry, where: e.id != ^entry.id),
      set: [inserted_at: DateTime.add(held, -1, :second)]
    )

    Repo.update_all(from(e in Palee.Undo.Entry, where: e.id == ^entry.id),
      set: [inserted_at: held]
    )
  end

  defp list_named(ctx, name) do
    ids =
      Repo.all(
        from(slot in Palee.Scheduling.ScheduledClass, where: slot.name == ^name, select: slot.id)
      )

    Scheduling.list_slots_by_ids(ctx.context, ids)
  end
end
