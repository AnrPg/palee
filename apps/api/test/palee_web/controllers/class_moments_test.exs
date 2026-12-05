defmodule PaleeWeb.ClassMomentsTest do
  @moduledoc """
  ADR-850 «Πριν & μετά το τμήμα»: the 5′-before check-in, the 15′-after
  «Πώς πήγε;», their lock-screen buttons and the staff roster's «από ποιον».
  """

  use PaleeWeb.ConnCase, async: false
  use Oban.Testing, repo: Palee.Repo

  import Ecto.Query
  import Palee.TestFixtures

  alias Oban.Testing
  alias Palee.Application.{ClassMomentActions, ClassMoments}
  alias Palee.Notifications.Notification
  alias Palee.{Organizations, Repo, Scheduling}

  setup do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    admin = admin_fixture(%{nickname: "moments_admin"})
    member = user_fixture(%{nickname: "moments_member"})
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(admin, :owner)
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member)

    {:ok, member_context} =
      Organizations.resolve_tenant_context(member, Organizations.legacy_organization_slug())

    workout = workout_fixture(admin, %{title: "Moments WOD"})
    slot = slot_fixture(workout, %{auto_approve: true, name: "CrossFit"})
    {:ok, booking} = Scheduling.submit_auto_approved_booking(member_context, member.id, slot.id)

    %{
      organization: organization,
      context: %{organization_id: organization.id},
      admin: admin,
      member: member,
      slot: slot,
      booking: booking,
      slug: Organizations.legacy_organization_slug()
    }
  end

  defp notifications(type, user_id) do
    Repo.all(
      from n in Notification,
        where: n.type == ^type and n.user_id == ^user_id,
        select: n
    )
  end

  defp sweep(ctx, moment, now),
    do: Testing.with_testing_mode(:inline, fn -> ClassMoments.sweep(ctx.context, moment, now) end)

  defp before_now(slot), do: DateTime.add(slot.scheduled_at, -4, :minute)
  defp after_now(slot), do: DateTime.add(slot.scheduled_at, 60 + 16, :minute)

  defp press(token, action) do
    build_conn()
    |> put_req_header("content-type", "application/json")
    |> post("/api/public/class-moments/actions", Jason.encode!(%{token: token, action: action}))
  end

  test "5′ before: once per seat, only without an attendance mark, with a working token", ctx do
    %{member: member, slot: slot} = ctx

    # Too early: nothing.
    sweep(ctx, :before, DateTime.add(slot.scheduled_at, -20, :minute))
    assert notifications(:class_starting_soon, member.id) == []

    sweep(ctx, :before, before_now(slot))
    sweep(ctx, :before, DateTime.add(before_now(slot), 1, :minute))

    assert [%{payload: payload}] = notifications(:class_starting_soon, member.id)
    assert payload["scheduled_class_id"] == slot.id
    assert payload["opening"] in [0, 1, 2]
    assert is_binary(payload["action_token"])
    assert payload["url"] =~ "/box"
  end

  test "5′ before is not sent once the person checked in", ctx do
    %{member: member, slot: slot} = ctx
    mark(ctx, member.id, "attended")
    sweep(ctx, :before, before_now(slot))
    assert notifications(:class_starting_soon, member.id) == []
  end

  test "the buttons: check-in from the lock screen and «Αργώ λίγο» to the planners", ctx do
    %{member: member, slot: slot, admin: admin} = ctx
    now = DateTime.add(slot.scheduled_at, -4, :minute)
    seat = seat(ctx)

    token = ClassMomentActions.token(:before, seat, now)

    # A wrong button for the moment, and a forged token.
    assert press(token, "feel:3") |> json_response(422)
    assert press(token <> "x", "check_in") |> json_response(404)

    Testing.with_testing_mode(:inline, fn ->
      assert {:ok, %{title: title, actions: [%{action: "check_in"}]}} =
               ClassMomentActions.perform(token, "late", nil, now)

      assert title =~ "late"
      # Once per person and class, even when pressed twice.
      ClassMomentActions.perform(token, "late", nil, now)
    end)

    assert [%{payload: late}] = notifications(:class_member_late, admin.id)
    assert late["person_nickname"] == "moments_member"
    assert late["url"] =~ "open_slot=#{slot.id}"

    # Check-in opens a little before the class; the class moves into its window.
    move_slot(slot, DateTime.add(DateTime.utc_now(), 4, :minute))
    seat = seat(ctx)
    token = ClassMomentActions.token(:before, seat, DateTime.utc_now())

    assert %{"title" => checked_in, "actions" => []} =
             press(token, "check_in") |> json_response(200)

    assert checked_in =~ "CrossFit"

    assert %{status: "attended"} =
             Scheduling.list_class_attendance_marks(ctx.context, [slot.id])[{slot.id, member.id}]
             |> Map.update!(:status, &to_string/1)

    # Staff see who checked in: the member, from the app.
    entry =
      build_conn()
      |> put_bearer_token(admin)
      |> get("/api/org/#{ctx.slug}/schedule?start_date=#{gym_today()}&days=7")
      |> json_response(200)
      |> Map.fetch!("slots")
      |> Enum.find(&(&1["id"] == slot.id))
      |> Map.fetch!("bookings")
      |> Enum.find(&(&1["user_id"] == member.id))

    assert entry["attendance_status"] == "attended"
    assert entry["attendance_source"] == "self"
    assert entry["attendance_marked_at"]
  end

  test "a token's buttons stop when its time is over", ctx do
    now = before_now(ctx.slot)
    token = ClassMomentActions.token(:before, seat(ctx), now)
    later = DateTime.add(ctx.slot.scheduled_at, 2, :hour)

    assert {:ok, %{title: "This has expired"}} =
             ClassMomentActions.perform(token, "check_in", nil, later)
  end

  test "15′ after: without a check-in too, once, and the answer lands in the Journal", ctx do
    %{member: member, slot: slot} = ctx
    move_slot(slot, DateTime.add(DateTime.utc_now(), -90, :minute))
    slot = Scheduling.get_slot(ctx.context, slot.id)

    sweep(ctx, :after, after_now(slot))
    sweep(ctx, :after, DateTime.add(after_now(slot), 1, :minute))

    assert [%{payload: payload}] = notifications(:class_how_did_it_go, member.id)
    assert payload["checked_in"] == false
    assert payload["url"] =~ "/journal?log_class=#{slot.id}"

    # The one-tap answer goes to the Journal and is read back in the app.
    token = ClassMomentActions.token(:after, seat(ctx), after_now(slot))

    assert %{"title" => title, "actions" => [%{"action" => "write"}], "url" => url} =
             press(token, "feel:3") |> json_response(200)

    assert title =~ "Great"
    assert url =~ "log_class=#{slot.id}"

    feel_path = "/api/org/#{ctx.slug}/me/classes/#{slot.id}/feel"

    assert %{"feel" => 3, "note_id" => note_id} =
             build_conn() |> put_bearer_token(member) |> get(feel_path) |> json_response(200)

    # Changed in the app: the same note.
    assert %{"feel" => 1, "note_id" => ^note_id} =
             build_conn()
             |> put_bearer_token(member)
             |> put_req_header("content-type", "application/json")
             |> put(feel_path, Jason.encode!(%{feel: 1}))
             |> json_response(200)

    assert build_conn()
           |> put_bearer_token(member)
           |> put_req_header("content-type", "application/json")
           |> put(feel_path, Jason.encode!(%{feel: 4}))
           |> json_response(422)

    # Someone without a seat cannot answer for the class.
    other = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(other)

    assert build_conn() |> put_bearer_token(other) |> get(feel_path) |> response(403)
  end

  test "15′ after without a check-in: «Ναι, πήγα» asks how it went, «Όχι σήμερα» takes it away",
       ctx do
    %{member: member, slot: slot} = ctx
    move_slot(slot, DateTime.add(DateTime.utc_now(), -90, :minute))
    slot = Scheduling.get_slot(ctx.context, slot.id)

    sweep(ctx, :after, after_now(slot))
    assert [%{deleted_at: nil}] = notifications(:class_how_did_it_go, member.id)
    token = ClassMomentActions.token(:after, seat(ctx), after_now(slot))

    assert %{"actions" => feels} = press(token, "went") |> json_response(200)
    assert Enum.map(feels, & &1["action"]) == ["feel:1", "feel:2", "feel:3"]

    assert %{"actions" => []} = press(token, "not_today") |> json_response(200)
    assert [%{deleted_at: %DateTime{}}] = notifications(:class_how_did_it_go, member.id)

    # The sweep does not ask again, and no attendance was written.
    sweep(ctx, :after, DateTime.add(after_now(slot), 2, :minute))
    assert [_only_one] = notifications(:class_how_did_it_go, member.id)
    assert Scheduling.get_attendance_for_user_class(ctx.context, member.id, slot.id) == nil
  end

  test "«Όχι σήμερα» in the app takes the question away; only for a seat in the class", ctx do
    %{member: member, slot: slot} = ctx
    move_slot(slot, DateTime.add(DateTime.utc_now(), -90, :minute))
    slot = Scheduling.get_slot(ctx.context, slot.id)
    sweep(ctx, :after, after_now(slot))
    assert [%{deleted_at: nil}] = notifications(:class_how_did_it_go, member.id)

    path = "/api/org/#{ctx.slug}/me/classes/#{slot.id}/not-today"
    assert build_conn() |> put_bearer_token(member) |> post(path) |> response(204)
    assert [%{deleted_at: %DateTime{}}] = notifications(:class_how_did_it_go, member.id)

    other = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(other)
    assert build_conn() |> put_bearer_token(other) |> post(path) |> response(404)
  end

  test "15′ after says «Μπράβο που ήρθες» with a check-in and is not sent after «Δεν ήρθε»",
       ctx do
    %{member: member, slot: slot} = ctx
    second = user_fixture(%{nickname: "moments_second"})
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(second)

    {:ok, second_context} =
      Organizations.resolve_tenant_context(second, Organizations.legacy_organization_slug())

    {:ok, _} = Scheduling.submit_auto_approved_booking(second_context, second.id, slot.id)

    move_slot(slot, DateTime.add(DateTime.utc_now(), -90, :minute))
    slot = Scheduling.get_slot(ctx.context, slot.id)
    mark(ctx, member.id, "attended")
    mark(ctx, second.id, "no_show")

    sweep(ctx, :after, after_now(slot))

    assert [%{payload: %{"checked_in" => true}}] =
             notifications(:class_how_did_it_go, member.id)

    assert notifications(:class_how_did_it_go, second.id) == []
  end

  test "the finish wizard's first step: «Πώς πήγε;» of the class a timer run was of", ctx do
    %{member: member, slot: slot} = ctx

    execution =
      build_conn()
      |> put_bearer_token(member)
      |> post("/api/executions", %{
        master_workout_id: slot.master_workout_id,
        source: "class_booking",
        source_reference_id: ctx.booking.id
      })
      |> json_response(201)
      |> get_in(["execution", "id"])

    move_slot(slot, DateTime.add(DateTime.utc_now(), -30, :minute))
    path = "/api/executions/#{execution}/class-feel"

    assert %{"feel" => nil, "scheduled_class_id" => slot_id} =
             build_conn() |> put_bearer_token(member) |> get(path) |> json_response(200)

    assert slot_id == slot.id

    assert %{"feel" => 2, "note_id" => note_id} =
             build_conn()
             |> put_bearer_token(member)
             |> put_req_header("content-type", "application/json")
             |> put(path, Jason.encode!(%{feel: 2}))
             |> json_response(200)

    # The same note the notification's answer and the Journal show.
    assert %{"feel" => 2, "note_id" => ^note_id} =
             build_conn()
             |> put_bearer_token(member)
             |> get("/api/org/#{ctx.slug}/me/classes/#{slot.id}/feel")
             |> json_response(200)

    # A run that is not of a class has no such step.
    own =
      build_conn()
      |> put_bearer_token(member)
      |> post("/api/executions", %{
        master_workout_id: slot.master_workout_id,
        source: "self_selected"
      })
      |> json_response(201)
      |> get_in(["execution", "id"])

    assert build_conn()
           |> put_bearer_token(member)
           |> get("/api/executions/#{own}/class-feel")
           |> json_response(404)
  end

  defp mark(ctx, user_id, status) do
    build_conn()
    |> put_bearer_token(ctx.admin)
    |> put_req_header("content-type", "application/json")
    |> post(
      "/api/org/#{ctx.slug}/admin/schedule/slots/#{ctx.slot.id}/attendance/#{user_id}",
      Jason.encode!(%{status: status})
    )
    |> json_response(200)
  end

  defp seat(ctx) do
    slot = Scheduling.get_slot(ctx.context, ctx.slot.id)

    %{
      organization_id: ctx.organization.id,
      scheduled_class_id: slot.id,
      booking_id: ctx.booking.id,
      user_id: ctx.member.id,
      scheduled_at: slot.scheduled_at,
      duration_minutes: slot.duration_minutes
    }
  end

  defp move_slot(slot, starts_at) do
    Repo.query!("UPDATE scheduled_classes SET scheduled_at = $1 WHERE id = $2", [
      DateTime.truncate(starts_at, :second),
      Ecto.UUID.dump!(slot.id)
    ])
  end
end
