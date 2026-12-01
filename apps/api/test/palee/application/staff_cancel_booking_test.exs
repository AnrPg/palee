defmodule Palee.Application.StaffCancelBookingTest do
  @moduledoc "ADR-904: staff cancel a member's seat from the class page."
  use Palee.DataCase, async: false
  use Oban.Testing, repo: Palee.Repo

  alias Palee.Application.{
    AdminRecordAttendance,
    AdminRemoveAttendance,
    StaffCancelBooking,
    SubmitBooking,
    WithdrawBooking
  }

  alias Palee.{Finance, Notifications, Organizations, Scheduling}

  import Palee.TestFixtures

  setup do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    admin = admin_fixture()
    admin_context = tenant_context(admin, :owner)
    workout = workout_fixture(admin)

    {:ok, _settings} =
      Finance.update_finance_settings(%{
        entitlement_enforcement_mode: "enforce_managed",
        entitlement_timezone: "Europe/Athens",
        payment_reminder_interval_days: 7
      })

    %{admin: admin, admin_context: admin_context, workout: workout}
  end

  defp tenant_context(actor, role \\ nil) do
    {:ok, _membership} = Organizations.ensure_legacy_membership_for_migration(actor, role)

    {:ok, context} =
      Organizations.resolve_tenant_context(actor, Organizations.legacy_organization_slug())

    context
  end

  # One visit and a 12-hour cutoff: whether the visit came back shows in
  # whether the member can book another class.
  defp member do
    {:ok, package} =
      Finance.create_package(%{
        name: "Package #{System.unique_integer([:positive])}",
        package_type: "class_pack",
        fields: %{
          "group_classes.visits" => %{"limit" => 1, "period" => "subscription_period"},
          "booking.cancellation_cutoff_hours" => 12
        }
      })

    user = user_fixture()
    context = tenant_context(user)

    {:ok, membership} =
      Finance.upsert_membership(user.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "direct"
      })

    {:ok, _subscription} = Finance.assign_package(membership.id, package.id, %{})
    {user, context}
  end

  defp slot(workout, hours),
    do: slot_fixture(workout, %{auto_approve: true, scheduled_at: hours_from_now(hours)})

  defp hours_from_now(hours),
    do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.add(hours * 3600, :second)

  defp visit_back?(context, member, workout) do
    match?({:ok, _}, SubmitBooking.call(context, member, slot(workout, 60).id))
  end

  test "before the cutoff staff cancel at once and the visit goes back", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member()
    class = slot(workout, 48)
    {:ok, booking} = SubmitBooking.call(context, member, class.id)

    assert {:ok, %{window: %{late: false, cutoff_minutes: 720}}} =
             StaffCancelBooking.preview(admin_context, booking.id)

    assert {:ok, %{overridden: false}} = StaffCancelBooking.call(admin_context, booking.id)
    assert Scheduling.get_booking(admin_context, booking.id) == nil
    assert visit_back?(context, member, workout)
  end

  test "past the cutoff staff must override it, and the visit still goes back", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member()
    class = slot(workout, 2)
    {:ok, booking} = SubmitBooking.call(context, member, class.id)

    assert {:error, {:cancellation_deadline_passed, %{late: true, cutoff_minutes: 720} = window}} =
             StaffCancelBooking.call(admin_context, booking.id)

    assert DateTime.compare(window.deadline, class.scheduled_at) == :lt
    assert Scheduling.get_booking(admin_context, booking.id)

    assert {:ok, %{overridden: true}} =
             StaffCancelBooking.call(admin_context, booking.id, override_deadline: true)

    assert visit_back?(context, member, workout)
  end

  test "the member's own late cancel still uses the visit", %{workout: workout} do
    {member, context} = member()
    {:ok, booking} = SubmitBooking.call(context, member, slot(workout, 2).id)

    assert {:ok, %{late_cancellation: true}} =
             WithdrawBooking.call(context, member.id, booking.id)

    refute visit_back?(context, member, workout)
  end

  test "the member hears that the box cancelled the seat", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member()
    class = slot(workout, 48)
    {:ok, booking} = SubmitBooking.call(context, member, class.id)

    assert {:ok, _} = StaffCancelBooking.call(admin_context, booking.id)
    Oban.drain_queue(queue: :notifications, with_safety: false)

    notice =
      member.id
      |> Notifications.list_for_user()
      |> Enum.find(&(&1.type == "booking_cancelled_by_staff"))

    assert notice.payload["scheduled_class_id"] == class.id
    assert notice.payload["waitlisted"] == false
  end

  test "a seat with recorded attendance is refused until «Ήρθε» is taken back", %{
    admin: admin,
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member()
    class = slot(workout, 48)
    {:ok, booking} = SubmitBooking.call(context, member, class.id)

    assert {:ok, _} =
             AdminRecordAttendance.call(admin_context, class.id, member.id, admin.id, %{
               "status" => "attended"
             })

    assert {:error, :booking_has_attendance} =
             StaffCancelBooking.call(admin_context, booking.id, override_deadline: true)

    assert {:error, :booking_has_attendance} =
             WithdrawBooking.call(context, member.id, booking.id)

    assert {:ok, _} = AdminRemoveAttendance.call(admin_context, class.id, member.id, admin.id)
    assert {:ok, _} = StaffCancelBooking.call(admin_context, booking.id)
    assert visit_back?(context, member, workout)
  end

  test "a member cannot cancel someone else's seat as staff", %{workout: workout} do
    {member, context} = member()
    {_other, other_context} = member()
    {:ok, booking} = SubmitBooking.call(context, member, slot(workout, 48).id)

    assert {:error, _forbidden} = StaffCancelBooking.call(other_context, booking.id)
    assert {:error, :not_found} = StaffCancelBooking.call(context, Ecto.UUID.generate())
  end
end
