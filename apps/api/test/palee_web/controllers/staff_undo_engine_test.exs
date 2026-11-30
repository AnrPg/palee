defmodule PaleeWeb.StaffUndoEngineTest do
  @moduledoc """
  ADR-860 engine rules found in review: «Ήρθε» undone puts back the mark it
  replaced; a run that raises or a refusal that will not change leaves the
  stack (it never blocks older actions); the route's capabilities are
  needed again to undo; `expect_id` refuses a different row on top; redo is
  gone once something newer was done; an offer belongs only to its own
  route; members who heard of an action are asked about first.
  """

  use PaleeWeb.ConnCase, async: false

  import Ecto.Query, only: [from: 2]
  import Palee.TestFixtures

  alias Palee.{Organizations, Repo, Scheduling, Undo}
  alias PaleeWeb.Plugs.OfferUndo

  setup %{conn: conn} do
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])
    admin = admin_fixture(%{nickname: "undo_eng_admin"})
    member = user_fixture(%{nickname: "undo_eng_member"})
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
      member_conn: put_bearer_token(conn, member),
      staff: "/api/org/#{slug}/staff"
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp booked_slot(ctx) do
    workout = workout_fixture(ctx.admin)
    class_type = class_type_fixture(%{name: "Undo Engine Class"})

    slot =
      ctx.admin_conn
      |> send_json(:post, "/api/org/#{ctx.slug}/admin/schedule/slots", %{
        master_workout_id: workout.id,
        class_type_id: class_type.id,
        scheduled_at:
          DateTime.utc_now() |> DateTime.add(3600, :second) |> DateTime.truncate(:second),
        capacity: 8,
        auto_approve: true,
        booking_timeout_minutes: 30
      })
      |> json_response(201)
      |> Map.fetch!("slot")

    ctx.member_conn
    |> send_json(:post, "/api/org/#{ctx.slug}/bookings", %{slot_id: slot["id"]})
    |> json_response(201)

    slot
  end

  defp mark(ctx, slot, status) do
    path =
      "/api/org/#{ctx.slug}/admin/schedule/slots/#{slot["id"]}/attendance/#{ctx.member.id}"

    send_json(ctx.admin_conn, :post, path, %{status: status})
  end

  defp status(ctx, slot) do
    case Scheduling.get_attendance_for_user_class(ctx.context, ctx.member.id, slot["id"]) do
      nil -> nil
      attendance -> attendance.status
    end
  end

  defp undo(ctx, body \\ %{}), do: send_json(ctx.admin_conn, :post, "#{ctx.staff}/undo", body)
  defp redo(ctx, body \\ %{}), do: send_json(ctx.admin_conn, :post, "#{ctx.staff}/redo", body)

  defp row_status(id), do: Repo.get(Palee.Undo.Entry, id).status

  describe "«Ήρθε»" do
    test "over no mark: undo removes it, redo records it again", ctx do
      slot = booked_slot(ctx)
      assert mark(ctx, slot, "attended") |> json_response(200)
      assert status(ctx, slot) == "attended"

      assert %{"done" => %{"action" => "attendance.record"}} = undo(ctx) |> json_response(200)
      assert status(ctx, slot) == nil

      assert redo(ctx) |> json_response(200)
      assert status(ctx, slot) == "attended"

      assert undo(ctx) |> json_response(200)
      assert status(ctx, slot) == nil
    end

    test "over a no-show: undo puts the no-show back, redo marks it attended", ctx do
      slot = booked_slot(ctx)
      assert mark(ctx, slot, "no_show") |> json_response(200)
      conn = mark(ctx, slot, "attended")
      assert json_response(conn, 200)
      assert get_resp_header(conn, "x-palee-undo") != []

      assert undo(ctx) |> json_response(200)
      assert status(ctx, slot) == "no_show"

      assert redo(ctx) |> json_response(200)
      assert status(ctx, slot) == "attended"
    end

    test "changed by hand since: the undo is a conflict", ctx do
      slot = booked_slot(ctx)
      assert mark(ctx, slot, "attended") |> json_response(200)

      {:ok, _} =
        Scheduling.record_attendance(ctx.context, %{
          "scheduled_class_id" => slot["id"],
          "user_id" => ctx.member.id,
          "status" => "no_show"
        })

      assert %{"code" => "undo_conflict"} = undo(ctx) |> json_response(409)
    end
  end

  describe "rows that can never run leave the stack" do
    test "a refusal that will not change is undo_refused and the older action is reached",
         ctx do
      {:ok, older} =
        Undo.record(ctx.context, %{
          action: "space.archive",
          kind: "reversible",
          undo_op: "space.restore",
          undo_args: %{"id" => Ecto.UUID.generate()},
          subject: %{}
        })

      {:ok, top} =
        Undo.record(ctx.context, %{
          action: "attendance.remove",
          kind: "reversible",
          undo_op: "attendance.record",
          undo_args: %{"slot_id" => Ecto.UUID.generate(), "user_id" => ctx.member.id},
          subject: %{}
        })

      assert %{"code" => "undo_refused", "details" => %{"reason" => _reason}} =
               undo(ctx) |> json_response(409)

      assert row_status(top.id) == "discarded"

      assert %{
               "code" => "undo_refused",
               "details" => %{"entry" => %{"id" => older_id}, "reason" => "not_found"}
             } = undo(ctx) |> json_response(409)

      assert older_id == older.id
    end

    test "a run that raises discards its row", ctx do
      {:ok, entry} =
        Undo.record(ctx.context, %{
          action: "attendance.record",
          kind: "reversible",
          undo_op: "attendance.remove",
          undo_args: %{"slot_id" => "not-a-uuid", "user_id" => "nope"},
          subject: %{}
        })

      raised =
        try do
          undo(ctx)
          false
        rescue
          _error -> true
        end

      assert raised
      assert row_status(entry.id) == "discarded"
      assert %{"code" => "nothing_to_undo"} = undo(ctx) |> json_response(422)
    end

    test "a row left running by a run that died is discarded after a minute", ctx do
      {:ok, entry} =
        Undo.record(ctx.context, %{
          action: "space.archive",
          kind: "reversible",
          undo_op: "space.restore",
          undo_args: %{"id" => Ecto.UUID.generate()},
          subject: %{}
        })

      stale = DateTime.add(DateTime.utc_now(), -120, :second)

      Repo.update_all(
        from(e in Palee.Undo.Entry, where: e.id == ^entry.id),
        set: [status: "undoing", changed_at: stale]
      )

      assert {:ok, %{undo: nil}} = Undo.state(ctx.context)
      assert row_status(entry.id) == "discarded"
    end
  end

  test "without the route's capability any more, the undo is refused (forbidden)", ctx do
    {:ok, entry} =
      Undo.record(ctx.context, %{
        action: "space.archive",
        kind: "reversible",
        undo_op: "space.restore",
        undo_args: %{"id" => Ecto.UUID.generate()},
        capabilities: ["a_capability_nobody_holds"],
        subject: %{}
      })

    assert %{"code" => "undo_refused", "details" => %{"reason" => "forbidden"}} =
             undo(ctx) |> json_response(409)

    assert row_status(entry.id) == "discarded"
  end

  test "the route's capabilities are stored with the row", ctx do
    space =
      ctx.admin_conn
      |> send_json(:post, "#{ctx.staff}/spaces", %{name: "Caps Hall"})
      |> json_response(201)
      |> Map.fetch!("space")

    conn = send_json(ctx.admin_conn, :post, "#{ctx.staff}/spaces/#{space["id"]}/archive")
    assert json_response(conn, 200)

    {:ok, %{undo: entry}} = Undo.state(ctx.context)
    assert entry.capabilities != []
  end

  test "expect_id: another row on top answers not_on_top and runs nothing", ctx do
    {:ok, _entry} =
      Undo.record(ctx.context, %{
        action: "space.archive",
        kind: "reversible",
        undo_op: "space.restore",
        undo_args: %{"id" => Ecto.UUID.generate()},
        subject: %{}
      })

    assert %{"code" => "not_on_top", "details" => %{"state" => %{"undo" => %{}}}} =
             undo(ctx, %{expect_id: Ecto.UUID.generate()}) |> json_response(409)
  end

  test "a newer action after an undo ends its redo, even if recorded while it ran", ctx do
    slot = booked_slot(ctx)
    assert mark(ctx, slot, "attended") |> json_response(200)
    assert undo(ctx) |> json_response(200)

    {:ok, %{redo: %{} = undone}} = Undo.state(ctx.context)
    later = DateTime.add(undone.changed_at, 1, :second)

    {:ok, newer} = Undo.record(ctx.context, %{action: "payment.record", kind: "finance"})

    Repo.update_all(
      from(e in Palee.Undo.Entry, where: e.id == ^undone.id),
      set: [status: "undone"]
    )

    Repo.update_all(
      from(e in Palee.Undo.Entry, where: e.id == ^newer.id),
      set: [inserted_at: later]
    )

    assert {:ok, %{redo: nil}} = Undo.state(ctx.context)
  end

  describe "offers" do
    test "two offers in one request make it not undoable" do
      Undo.clear_offer()
      :ok = Undo.offer(%{undo: {"space.restore", %{id: "a"}}})
      :ok = Undo.offer(%{undo: {"space.restore", %{id: "b"}}})
      assert Undo.take_offer() == :ambiguous
    end

    test "an offer of a use case reused by another route is not stored", ctx do
      conn =
        build_conn(:post, "/api/org/#{ctx.slug}/admin/trials/#{Ecto.UUID.generate()}/attendance")
        |> Plug.Conn.put_private(:phoenix_controller, PaleeWeb.AdminTrialController)
        |> Plug.Conn.put_private(:phoenix_action, :attendance)
        |> Plug.Conn.assign(:tenant_context, ctx.context)
        |> OfferUndo.call([])

      :ok =
        Undo.offer(%{
          undo: {"attendance.remove", %{slot_id: "s", user_id: "u"}},
          redo: {"attendance.record", %{slot_id: "s", user_id: "u"}}
        })

      conn = Plug.Conn.send_resp(conn, 200, "{}")

      assert get_resp_header(conn, "x-palee-undo") == []
      assert {:ok, %{undo: nil}} = Undo.state(ctx.context)
    end
  end

  test "members heard of it: undo asks first, then runs with confirm_notice", ctx do
    space =
      ctx.admin_conn
      |> send_json(:post, "#{ctx.staff}/spaces", %{name: "Notice Hall"})
      |> json_response(201)
      |> Map.fetch!("space")

    assert send_json(ctx.admin_conn, :post, "#{ctx.staff}/spaces/#{space["id"]}/archive")
           |> json_response(200)

    {:ok, %{undo: entry}} = Undo.state(ctx.context)
    held = DateTime.add(DateTime.utc_now(), -(Undo.hold_seconds() + 1), :second)

    Repo.update_all(
      from(e in Palee.Undo.Entry, where: e.id == ^entry.id),
      set: [notice: true, inserted_at: held]
    )

    # The space's creation (also undoable) stays below the archive.
    Repo.update_all(
      from(e in Palee.Undo.Entry, where: e.id != ^entry.id),
      set: [inserted_at: DateTime.add(held, -1, :second)]
    )

    assert %{"code" => "notice_confirm_required", "details" => %{"entry" => %{"notice" => true}}} =
             undo(ctx, %{expect_id: entry.id}) |> json_response(409)

    assert %{"done" => %{"id" => id}} =
             undo(ctx, %{expect_id: entry.id, confirm_notice: true}) |> json_response(200)

    assert id == entry.id
  end

  describe "atomic: an undo of many steps that stops halfway takes back all it wrote" do
    setup do
      # `:undo_test_areas` (config/test.exs) compiles this hook in.
      Application.put_env(:palee, :undo_extra_areas, [Palee.TestSupport.HalfwayUndoArea])
      on_exit(fn -> Application.delete_env(:palee, :undo_extra_areas) end)
      Phoenix.PubSub.subscribe(Palee.PubSub, Palee.TestSupport.HalfwayUndoArea.topic())
      :ok
    end

    defp halfway(ctx, ending) do
      {:ok, entry} =
        Undo.record(ctx.context, %{
          action: "test.halfway",
          kind: "reversible",
          undo_op: "test.halfway",
          undo_args: %{"names" => ["Half A", "Half B"], "end" => ending},
          subject: %{}
        })

      entry
    end

    defp spaces(ctx) do
      ctx.context
      |> Palee.Spaces.list_spaces(%{})
      |> Enum.map(& &1.name)
      |> Enum.filter(&String.starts_with?(&1, "Half"))
    end

    test "a refusal after two writes: nothing stays, nobody heard, the row leaves", ctx do
      entry = halfway(ctx, "refused")

      assert %{"code" => "undo_refused", "details" => %{"reason" => "not_found"}} =
               undo(ctx) |> json_response(409)

      assert spaces(ctx) == []
      refute_received {:created, _name}
      assert row_status(entry.id) == "discarded"
    end

    test "a conflict after two writes: nothing stays and the row leaves", ctx do
      entry = halfway(ctx, "conflict")
      assert %{"code" => "undo_conflict"} = undo(ctx) |> json_response(409)
      assert spaces(ctx) == []
      refute_received {:created, _name}
      assert row_status(entry.id) == "discarded"
    end

    test "a raise after two writes: nothing stays and the row leaves", ctx do
      entry = halfway(ctx, "raise")

      raised =
        try do
          undo(ctx)
          false
        rescue
          _error -> true
        end

      assert raised
      assert spaces(ctx) == []
      refute_received {:created, _name}
      assert row_status(entry.id) == "discarded"
    end

    test "a transient failure: nothing stays and the row can be tried again", ctx do
      entry = halfway(ctx, "transient")
      assert %{"code" => "undo_busy"} = undo(ctx) |> json_response(409)
      assert spaces(ctx) == []
      refute_received {:created, _name}
      assert row_status(entry.id) == "done"
    end

    test "a statement the database refused: a clean refusal, nothing stays", ctx do
      entry = halfway(ctx, "db_failed")

      assert %{"code" => "undo_refused", "details" => %{"reason" => "not_found"}} =
               undo(ctx) |> json_response(409)

      assert spaces(ctx) == []
      refute_received {:created, _name}
      assert row_status(entry.id) == "discarded"
    end

    # The connection a statement after an inner rollback breaks is the test
    # sandbox's own, so only the answer is checked here.
    test "an inner transaction rolled back: a clean refusal, not a 500", ctx do
      _entry = halfway(ctx, "inner_rollback")

      assert %{"code" => "undo_refused", "details" => %{"reason" => "invalid"}} =
               undo(ctx) |> json_response(409)
    end

    test "an operation answering something unexpected: a refusal, nothing stays", ctx do
      entry = halfway(ctx, "bare_ok")

      assert %{"code" => "undo_refused", "details" => %{"reason" => "invalid"}} =
               undo(ctx) |> json_response(409)

      assert spaces(ctx) == []
      assert row_status(entry.id) == "discarded"
    end

    test "a deadlock: nothing stays and the row can be tried again", ctx do
      entry = halfway(ctx, "deadlock")
      assert %{"code" => "undo_busy"} = undo(ctx) |> json_response(409)
      assert spaces(ctx) == []
      refute_received {:created, _name}
      assert row_status(entry.id) == "done"
    end

    test "a whole run keeps every step and the hints go out after the commit", ctx do
      {:ok, entry} =
        Undo.record(ctx.context, %{
          action: "test.halfway",
          kind: "reversible",
          undo_op: "test.whole",
          undo_args: %{"names" => ["Half A", "Half B"]},
          subject: %{}
        })

      assert undo(ctx) |> json_response(200)
      assert Enum.sort(spaces(ctx)) == ["Half A", "Half B"]
      assert_received {:created, "Half A"}
      assert_received {:created, "Half B"}
      assert row_status(entry.id) == "undone"
    end
  end

  describe "«Ήρθε» over a mark that gave the visit back" do
    test "over a cancellation: no undo is offered (the visit stays as the mark left it)", ctx do
      slot = booked_slot(ctx)
      assert mark(ctx, slot, "cancelled") |> json_response(200)
      conn = mark(ctx, slot, "attended")
      assert json_response(conn, 200)
      assert get_resp_header(conn, "x-palee-undo") == []
    end
  end
end
