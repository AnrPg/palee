defmodule PaleeWeb.StaffCancelBookingControllerTest do
  @moduledoc """
  ADR-904: `GET /admin/bookings/:id/cancellation` and
  `DELETE /admin/bookings/:id`: past the member's cutoff the cancel is
  refused until staff override it, and the override is its own action in
  the «Αρχείο ενεργειών».
  """
  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{ActivityLog, Organizations, Repo, Scheduling}

  setup %{conn: conn} do
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    admin = admin_fixture(%{nickname: "cancel_admin"})
    member = user_fixture(%{nickname: "cancel_member"})
    other = user_fixture(%{nickname: "cancel_other"})
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(admin, :owner)
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member)
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(other)
    slug = Organizations.legacy_organization_slug()
    {:ok, context} = Organizations.resolve_tenant_context(admin, slug)

    ctx = %{
      admin: admin,
      member: member,
      slug: slug,
      context: context,
      admin_conn: put_bearer_token(conn, admin),
      member_conn: put_bearer_token(conn, member),
      other_conn: put_bearer_token(conn, other)
    }

    # The box's own cutoff: two hours before the class.
    ctx.admin_conn
    |> send_json(:patch, "/api/org/#{slug}/admin/settings", %{
      scheduling: %{default_cancellation_cutoff_minutes: 120}
    })
    |> json_response(200)

    ctx
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp booking(ctx, minutes_ahead) do
    workout = workout_fixture(ctx.admin)
    class_type = class_type_fixture(%{name: "Cancel Class #{System.unique_integer([:positive])}"})

    slot =
      ctx.admin_conn
      |> send_json(:post, "/api/org/#{ctx.slug}/admin/schedule/slots", %{
        master_workout_id: workout.id,
        class_type_id: class_type.id,
        scheduled_at:
          DateTime.utc_now()
          |> DateTime.add(minutes_ahead * 60, :second)
          |> DateTime.truncate(:second),
        capacity: 8,
        auto_approve: true,
        booking_timeout_minutes: nil
      })
      |> json_response(201)
      |> Map.fetch!("slot")

    ctx.member_conn
    |> send_json(:post, "/api/org/#{ctx.slug}/bookings", %{slot_id: slot["id"]})
    |> json_response(201)
    |> get_in(["booking", "id"])
  end

  defp actions(ctx) do
    {:ok, %{entries: entries}} = ActivityLog.list(ctx.context, %{})
    Enum.map(entries, & &1.action)
  end

  test "before the cutoff staff cancel at once", ctx do
    id = booking(ctx, 600)
    base = "/api/org/#{ctx.slug}/admin/bookings/#{id}"

    assert %{"window" => %{"late" => false, "cutoff_minutes" => 120}} =
             ctx.admin_conn |> send_json(:get, "#{base}/cancellation") |> json_response(200)

    assert %{"ok" => true, "deadline_overridden" => false} =
             ctx.admin_conn |> send_json(:delete, base) |> json_response(200)

    assert Scheduling.get_booking(ctx.context, id) == nil
    assert "booking.cancel" in actions(ctx)
  end

  test "past the cutoff it is refused until staff override it, which is logged", ctx do
    id = booking(ctx, 60)
    base = "/api/org/#{ctx.slug}/admin/bookings/#{id}"

    assert %{
             "code" => "cancellation_deadline_passed",
             "details" => %{"late" => true, "cutoff_minutes" => 120, "deadline" => deadline}
           } = ctx.admin_conn |> send_json(:delete, base) |> json_response(409)

    assert is_binary(deadline)
    assert Scheduling.get_booking(ctx.context, id)

    assert %{"deadline_overridden" => true} =
             ctx.admin_conn
             |> send_json(:delete, "#{base}/override-deadline")
             |> json_response(200)

    assert "booking.cancel_deadline_override" in actions(ctx)
  end

  test "another member cannot use the staff route", ctx do
    id = booking(ctx, 600)

    conn = send_json(ctx.other_conn, :delete, "/api/org/#{ctx.slug}/admin/bookings/#{id}")
    assert conn.status in [401, 403]
    assert Scheduling.get_booking(ctx.context, id)
  end
end
