defmodule Palee.Application.PlaceMemberInClassTest do
  @moduledoc "ADR-232: staff booking a member into a class or moving them."
  use Palee.DataCase, async: false

  alias Palee.Application.{GetClassPlacementOptions, PlaceMemberInClass, SubmitBooking}
  alias Palee.{ActivityLog, Finance, Organizations, Scheduling}

  import Palee.TestFixtures

  setup do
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

    %{admin_context: admin_context, workout: workout}
  end

  defp tenant_context(actor, role \\ nil) do
    {:ok, _membership} = Organizations.ensure_legacy_membership_for_migration(actor, role)

    {:ok, context} =
      Organizations.resolve_tenant_context(actor, Organizations.legacy_organization_slug())

    context
  end

  # One visit and a 12-hour cancellation cutoff: a move that charged a late
  # cancellation, or needed a second visit, is refused.
  defp member_with_one_visit do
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

  defp slot(workout, attrs), do: slot_fixture(workout, Map.merge(%{auto_approve: true}, attrs))

  defp hours_from_now(hours),
    do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.add(hours * 3600, :second)

  defp status(booking_id) do
    case Repo.get(Palee.Scheduling.Booking, booking_id) do
      nil -> :withdrawn
      booking -> booking.status
    end
  end

  test "a move inside the cancellation cutoff reuses the visit instead of charging it", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member_with_one_visit()
    soon = slot(workout, %{scheduled_at: hours_from_now(2)})
    other = slot(workout, %{scheduled_at: hours_from_now(4), auto_approve: false})

    assert {:ok, booking} = SubmitBooking.call(context, member, soon.id)

    assert {:ok, %{booking: moved, previous_booking_id: previous_id}} =
             PlaceMemberInClass.call(admin_context, member.id, %{
               slot_id: other.id,
               from_booking_id: booking.id
             })

    assert previous_id == booking.id
    # Placed by staff: approved at once, although the class asks for approval.
    assert moved.status == :approved
    assert moved.scheduled_class_id == other.id
    assert status(booking.id) == :withdrawn

    # Still one visit committed in all: the move neither consumed the old one
    # as a late cancellation nor took a second.
    third = slot(workout, %{scheduled_at: hours_from_now(30)})

    assert {:error, :finance_allowance_exhausted, %{limit: 1, committed: 1}} =
             SubmitBooking.call(context, member, third.id)
  end

  test "a refused move leaves the old booking and its visit as they were", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member_with_one_visit()
    {other_member, other_context} = member_with_one_visit()
    soon = slot(workout, %{scheduled_at: hours_from_now(2)})
    full = slot(workout, %{scheduled_at: hours_from_now(4), capacity: 1})

    assert {:ok, booking} = SubmitBooking.call(context, member, soon.id)
    assert {:ok, _taken} = SubmitBooking.call(other_context, other_member, full.id)

    assert {:error, :slot_full} =
             PlaceMemberInClass.call(admin_context, member.id, %{
               slot_id: full.id,
               from_booking_id: booking.id
             })

    assert status(booking.id) == :approved

    third = slot(workout, %{scheduled_at: hours_from_now(30)})

    assert {:error, :finance_allowance_exhausted, %{limit: 1, committed: 1}} =
             SubmitBooking.call(context, member, third.id)
  end

  test "staff place a member before the member's own booking window opens", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member_with_one_visit()
    far = slot(workout, %{scheduled_at: hours_from_now(72)})

    {:ok, _settings} =
      Scheduling.update_settings(admin_context, %{default_booking_window_days: 1})

    assert {:error, :booking_window_closed, _details} =
             SubmitBooking.call(context, member, far.id)

    assert {:ok, %{booking: %{status: :approved}, previous_booking_id: nil}} =
             PlaceMemberInClass.call(admin_context, member.id, %{slot_id: far.id})
  end

  describe "at any time (ANR 2026-12-02)" do
    # The schedule refuses a new class in the past: make one, then move it back.
    defp past_slot(workout, hours_ago, attrs) do
      created = slot(workout, Map.merge(%{scheduled_at: hours_from_now(48)}, attrs))
      at = hours_from_now(-hours_ago)

      Palee.Scheduling.ScheduledClass
      |> Ecto.Query.where([s], s.id == ^created.id)
      |> Repo.update_all(set: [scheduled_at: at])

      %{created | scheduled_at: at}
    end

    setup do
      ActivityLog.clear_notes()
      on_exit(&ActivityLog.clear_notes/0)
      :ok
    end

    test "staff add a member to a class that already ended, noted as a sensitive action", %{
      admin_context: admin_context,
      workout: workout
    } do
      {member, context} = member_with_one_visit()
      ended = past_slot(workout, 3, %{duration_minutes: 60})

      # The member cannot book a past class themselves.
      assert {:error, :slot_in_past} = SubmitBooking.call(context, member, ended.id)

      assert {:ok, options} =
               GetClassPlacementOptions.call(admin_context, member.id, slot_id: ended.id)

      assert [%{slot_id: slot_id, blocked_reason: nil, waitlist: false}] = options.classes
      assert slot_id == ended.id

      assert {:ok, %{booking: %{status: :approved} = booking}} =
               PlaceMemberInClass.call(admin_context, member.id, %{slot_id: ended.id})

      assert booking.scheduled_class_id == ended.id

      notes = ActivityLog.take_notes()
      action = PlaceMemberInClass.after_end_action()
      assert notes.action == action
      assert notes.subject == %{"scheduled_class_id" => ended.id}
      assert notes.details["class_ended"] == true
      assert Palee.ActivityLog.Domain.Actions.sensitive?(action)

      # The visit was taken as for any booking.
      later = slot(workout, %{scheduled_at: hours_from_now(30)})

      assert {:error, :finance_allowance_exhausted, %{limit: 1, committed: 1}} =
               SubmitBooking.call(context, member, later.id)
    end

    test "a class that has started but not ended takes the member under the usual key", %{
      admin_context: admin_context,
      workout: workout
    } do
      {member, _context} = member_with_one_visit()
      live = past_slot(workout, 1, %{duration_minutes: 120})

      assert {:ok, %{booking: %{status: :approved}}} =
               PlaceMemberInClass.call(admin_context, member.id, %{slot_id: live.id})

      notes = ActivityLog.take_notes()
      refute Map.has_key?(notes, :action)
      assert notes.details["class_ended"] == false
    end

    test "a full class that has ended is full: no waitlist after the start", %{
      admin_context: admin_context,
      workout: workout
    } do
      {member, _context} = member_with_one_visit()
      {other, _other_context} = member_with_one_visit()
      ended = past_slot(workout, 3, %{capacity: 1})

      assert {:ok, _seat} = PlaceMemberInClass.call(admin_context, other.id, %{slot_id: ended.id})

      assert {:ok, %{classes: [%{blocked_reason: "slot_full", waitlist: false}]}} =
               GetClassPlacementOptions.call(admin_context, member.id, slot_id: ended.id)

      assert {:error, :slot_full} =
               PlaceMemberInClass.call(admin_context, member.id, %{slot_id: ended.id})
    end
  end

  test "the options list the member's bookings and say why a class cannot take them", %{
    admin_context: admin_context,
    workout: workout
  } do
    {member, context} = member_with_one_visit()
    {other_member, other_context} = member_with_one_visit()
    booked = slot(workout, %{scheduled_at: hours_from_now(2)})
    open = slot(workout, %{scheduled_at: hours_from_now(4)})
    full = slot(workout, %{scheduled_at: hours_from_now(6), capacity: 1})

    assert {:ok, booking} = SubmitBooking.call(context, member, booked.id)
    assert {:ok, _taken} = SubmitBooking.call(other_context, other_member, full.id)

    assert {:ok, options} = GetClassPlacementOptions.call(admin_context, member.id)

    assert options.timezone == Organizations.organization_timezone(admin_context.organization_id)
    assert [%{booking_id: booking_id, slot_id: booked_id, status: :approved}] = options.bookings
    assert {booking_id, booked_id} == {booking.id, booked.id}

    reasons = Map.new(options.classes, &{&1.slot_id, &1.blocked_reason})
    # The member's one visit is held by their booking: only a move can take them.
    assert reasons[open.id] == "finance_allowance_exhausted"
    # ADR-790: a full class offers its waitlist instead; the package decides.
    assert reasons[full.id] == "finance_allowance_exhausted"
    assert Enum.find(options.classes, &(&1.slot_id == full.id)).waitlist
    refute Map.has_key?(reasons, booked.id)

    # Checking the package reserved nothing.
    {fresh, _fresh_context} = member_with_one_visit()

    assert {:ok, %{bookings: [], classes: classes}} =
             GetClassPlacementOptions.call(admin_context, fresh.id)

    reasons = Map.new(classes, &{&1.slot_id, &1.blocked_reason})
    assert reasons[open.id] == nil
    assert reasons[booked.id] == nil
    assert {:ok, _options} = GetClassPlacementOptions.call(admin_context, fresh.id)

    assert {:ok, %{booking: %{status: :approved}}} =
             PlaceMemberInClass.call(admin_context, fresh.id, %{slot_id: open.id})
  end

  test "only members of the box are placed or listed", %{admin_context: admin_context} do
    athlete = user_fixture(%{role: :athlete})
    _context = tenant_context(athlete, :athlete)

    assert {:error, :class_placement_requires_member} =
             GetClassPlacementOptions.call(admin_context, athlete.id)
  end
end
