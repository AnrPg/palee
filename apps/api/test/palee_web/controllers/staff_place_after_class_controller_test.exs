defmodule PaleeWeb.StaffPlaceAfterClassControllerTest do
  @moduledoc """
  ANR 2026-12-02: staff add a member to a class at any time through
  `POST /admin/users/:id/class-placement`, even after the class ended. A
  class that had ended is its own sensitive action in the «Αρχείο
  ενεργειών» (`member.class_placement_after_end`, in the owner's summary);
  one that has not is the usual `member.class_placement`.
  """
  use PaleeWeb.ConnCase, async: false

  import Ecto.Query
  import Palee.TestFixtures

  alias Palee.{ActivityLog, Organizations, Repo}
  alias Palee.Scheduling.ScheduledClass

  setup %{conn: conn} do
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    admin = admin_fixture(%{nickname: "after_class_admin"})
    member = user_fixture(%{nickname: "after_class_member"})
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(admin, :owner)
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member)
    slug = Organizations.legacy_organization_slug()
    {:ok, context} = Organizations.resolve_tenant_context(admin, slug)

    %{
      admin: admin,
      member: member,
      slug: slug,
      context: context,
      admin_conn: put_bearer_token(conn, admin),
      member_conn: put_bearer_token(conn, member)
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  # The schedule takes only future classes: make one, then move its start.
  defp class_at(ctx, minutes_from_now) do
    workout = workout_fixture(ctx.admin)
    class_type = class_type_fixture(%{name: "After Class #{System.unique_integer([:positive])}"})

    slot =
      ctx.admin_conn
      |> send_json(:post, "/api/org/#{ctx.slug}/admin/schedule/slots", %{
        master_workout_id: workout.id,
        class_type_id: class_type.id,
        scheduled_at: DateTime.utc_now() |> DateTime.add(2, :day) |> DateTime.truncate(:second),
        duration_minutes: 60,
        capacity: 8,
        auto_approve: true,
        booking_timeout_minutes: nil
      })
      |> json_response(201)
      |> Map.fetch!("slot")

    at =
      DateTime.utc_now()
      |> DateTime.add(minutes_from_now * 60, :second)
      |> DateTime.truncate(:second)

    Repo.update_all(from(s in ScheduledClass, where: s.id == ^slot["id"]),
      set: [scheduled_at: at]
    )

    slot["id"]
  end

  defp entries(ctx) do
    {:ok, %{entries: entries}} = ActivityLog.list(ctx.context, %{})
    entries
  end

  defp place(ctx, slot_id) do
    ctx.admin_conn
    |> send_json(:post, "/api/org/#{ctx.slug}/admin/users/#{ctx.member.id}/class-placement", %{
      slot_id: slot_id
    })
  end

  test "a class that ended takes the member, logged as a sensitive action", ctx do
    slot_id = class_at(ctx, -180)

    # The member cannot book it themselves.
    assert %{"code" => "slot_in_past"} =
             ctx.member_conn
             |> send_json(:post, "/api/org/#{ctx.slug}/bookings", %{slot_id: slot_id})
             |> json_response(422)

    assert %{"classes" => [%{"slot_id" => ^slot_id, "blocked_reason" => nil}]} =
             ctx.admin_conn
             |> send_json(
               :get,
               "/api/org/#{ctx.slug}/admin/users/#{ctx.member.id}/class-placement?slot_id=#{slot_id}"
             )
             |> json_response(200)

    assert %{"booking" => %{"status" => "approved"}} = ctx |> place(slot_id) |> json_response(201)

    assert [entry] = Enum.filter(entries(ctx), &(&1.action == "member.class_placement_after_end"))
    assert entry.sensitive
    assert entry.person.id == ctx.member.id
    assert entry.subject["scheduled_class_id"] == slot_id
    assert entry.details["class_ended"] == true
  end

  test "a class that has not ended is the usual placement", ctx do
    slot_id = class_at(ctx, -30)

    assert %{"booking" => %{"status" => "approved"}} = ctx |> place(slot_id) |> json_response(201)

    actions = Enum.map(entries(ctx), & &1.action)
    assert "member.class_placement" in actions
    refute "member.class_placement_after_end" in actions
  end
end
