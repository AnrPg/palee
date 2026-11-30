defmodule PaleeWeb.Undo.FacilityUndoTest do
  @moduledoc """
  ADR-860 for places and equipment: the inventory, the cleaning log's
  settings, doors, the check-in desk and its settings, box screens,
  branches and a client's fitness card are undone and redone through the
  screens' own rules; a change by someone else in between refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Access, BoxScreens, Facility, Inventory, Organizations, Repo}

  setup %{conn: conn} do
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    staff = fn role ->
      user = if role == :owner, do: admin_fixture(), else: user_fixture()
      {:ok, _} = Organizations.ensure_legacy_membership_for_migration(user, role)
      {user, put_bearer_token(conn, user)}
    end

    {owner_user, owner} = staff.(:owner)
    {other_user, other} = staff.(:admin)
    slug = Organizations.legacy_organization_slug()
    {:ok, context} = Organizations.resolve_tenant_context(owner_user, slug)

    %{
      owner: owner,
      other: other,
      other_user: other_user,
      context: context,
      staff: "/api/org/#{slug}/staff",
      admin: "/api/org/#{slug}/admin"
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

  defp post!(ctx, path, body, status \\ 201),
    do: ctx.owner |> send_json(:post, path, body) |> json_response(status)

  describe "inventory" do
    test "a machine added, edited, placed and archived goes back", ctx do
      %{"machine" => %{"id" => id}} =
        post!(ctx, "#{ctx.staff}/inventory/machines", %{name: "Rower", quantity: 2})

      undo(ctx)
      assert Inventory.get_machine(ctx.context, id).archived_at
      redo(ctx)
      refute Inventory.get_machine(ctx.context, id).archived_at

      ctx.owner
      |> send_json(:patch, "#{ctx.staff}/inventory/machines/#{id}", %{
        name: "Concept2",
        purchased_on: "2026-01-15"
      })
      |> json_response(200)

      undo(ctx)

      assert %{name: "Rower", purchased_on: nil} = Inventory.get_machine(ctx.context, id)
      redo(ctx)

      assert %{name: "Concept2", purchased_on: ~D[2026-01-15]} =
               Inventory.get_machine(ctx.context, id)

      %{"space" => %{"id" => space_id}} = post!(ctx, "#{ctx.staff}/spaces", %{name: "Hall"})

      ctx.owner
      |> send_json(:put, "#{ctx.staff}/inventory/machines/#{id}/placements", %{
        placements: [%{space_id: space_id, quantity: 2}]
      })
      |> json_response(200)

      undo(ctx)
      assert Inventory.list_placements(ctx.context, %{machine_ids: [id]}) == []
      redo(ctx)
      assert [%{quantity: 2}] = Inventory.list_placements(ctx.context, %{machine_ids: [id]})

      post!(ctx, "#{ctx.staff}/inventory/machines/#{id}/archive", %{}, 200)
      undo(ctx)
      refute Inventory.get_machine(ctx.context, id).archived_at
      redo(ctx)
      assert Inventory.get_machine(ctx.context, id).archived_at
    end

    test "an edit of a machine by someone else refuses the undo", ctx do
      %{"machine" => %{"id" => id}} =
        post!(ctx, "#{ctx.staff}/inventory/machines", %{name: "Bike"})

      ctx.owner
      |> send_json(:patch, "#{ctx.staff}/inventory/machines/#{id}", %{name: "Echo bike"})
      |> json_response(200)

      ctx.other
      |> send_json(:patch, "#{ctx.staff}/inventory/machines/#{id}", %{name: "Assault bike"})
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = undo(ctx, 409)
      assert Inventory.get_machine(ctx.context, id).name == "Assault bike"
    end

    test "a consumable added, edited and archived goes back", ctx do
      %{"supply" => %{"id" => id}} =
        post!(ctx, "#{ctx.staff}/inventory/supplies", %{name: "Chalk", unit: "kg"})

      undo(ctx)
      assert Inventory.get_supply(ctx.context, id).archived_at
      redo(ctx)

      ctx.owner
      |> send_json(:patch, "#{ctx.staff}/inventory/supplies/#{id}", %{
        name: "Liquid chalk",
        consumption_speed: "fast"
      })
      |> json_response(200)

      undo(ctx)

      assert %{name: "Chalk", consumption_speed: :regular, archived_at: nil} =
               Inventory.get_supply(ctx.context, id)

      redo(ctx)

      assert %{name: "Liquid chalk", consumption_speed: :fast} =
               Inventory.get_supply(ctx.context, id)

      post!(ctx, "#{ctx.staff}/inventory/supplies/#{id}/archive", %{}, 200)
      undo(ctx)
      refute Inventory.get_supply(ctx.context, id).archived_at
      redo(ctx)
      assert Inventory.get_supply(ctx.context, id).archived_at
    end
  end

  describe "cleaning" do
    test "areas and schedules go back", ctx do
      areas = fn ->
        ctx.owner
        |> recycle()
        |> get("#{ctx.staff}/cleaning/areas?include_archived=true")
        |> json_response(200)
        |> Map.fetch!("areas")
      end

      %{"area" => %{"id" => id}} =
        post!(ctx, "#{ctx.staff}/cleaning/areas", %{name: "Showers", tasks: ["Floor"]})

      undo(ctx)
      assert Palee.Spaces.get_space(ctx.context, id).archived_at
      redo(ctx)
      refute Palee.Spaces.get_space(ctx.context, id).archived_at

      ctx.owner
      |> send_json(:patch, "#{ctx.staff}/cleaning/areas/#{id}", %{tasks: ["Floor", "Mirrors"]})
      |> json_response(200)

      undo(ctx)
      assert Palee.Spaces.get_space(ctx.context, id).tasks == ["Floor"]
      redo(ctx)
      assert Palee.Spaces.get_space(ctx.context, id).tasks == ["Floor", "Mirrors"]

      post!(ctx, "#{ctx.staff}/cleaning/areas/#{id}/archive", %{}, 200)
      undo(ctx)
      refute Palee.Spaces.get_space(ctx.context, id).archived_at
      assert Enum.any?(areas.(), &(&1["id"] == id))
      redo(ctx)
      assert Palee.Spaces.get_space(ctx.context, id).archived_at
      undo(ctx)

      schedule = fn -> Palee.Application.CleaningLog.schedule(ctx.context, id) end

      ctx.owner
      |> send_json(:put, "#{ctx.staff}/cleaning/schedules/#{id}", %{
        weekdays: [1, 3],
        times: ["09:00"],
        comment: "Morning"
      })
      |> json_response(200)

      undo(ctx)
      assert schedule.() == nil
      redo(ctx)
      assert %{"weekdays" => [1, 3], "comment" => "Morning"} = schedule.()

      conn = send_json(ctx.owner, :delete, "#{ctx.staff}/cleaning/schedules/#{id}")
      assert response(conn, 204)
      assert %{"action" => "cleaning.schedule_delete"} = offered(conn)

      undo(ctx)
      assert %{"weekdays" => [1, 3], "times" => ["09:00:00"]} = schedule.()
      redo(ctx)
      assert schedule.() == nil
    end
  end

  describe "doors, check-in and branches" do
    setup ctx do
      %{"location" => location} =
        post!(ctx, "#{ctx.admin}/locations", %{name: "Harbour", address: "Pier 1"})

      Map.put(ctx, :location, location)
    end

    test "a branch added, edited and archived goes back", ctx do
      id = ctx.location["id"]
      undo(ctx)
      assert Facility.get_location(ctx.context, id).archived_at
      redo(ctx)
      refute Facility.get_location(ctx.context, id).archived_at

      ctx.owner
      |> send_json(:patch, "#{ctx.admin}/locations/#{id}", %{name: "Harbour West", city: "Pireas"})
      |> json_response(200)

      undo(ctx)
      assert %{name: "Harbour", city: nil} = Facility.get_location(ctx.context, id)
      redo(ctx)
      assert %{name: "Harbour West", city: "Pireas"} = Facility.get_location(ctx.context, id)

      post!(ctx, "#{ctx.admin}/locations/#{id}/archive", %{}, 200)
      undo(ctx)
      refute Facility.get_location(ctx.context, id).archived_at
      redo(ctx)
      assert Facility.get_location(ctx.context, id).archived_at
    end

    test "a door added is taken back; an edit goes back", ctx do
      %{"door" => %{"id" => id}} =
        post!(ctx, "#{ctx.admin}/doors", %{
          name: "Main",
          location_id: ctx.location["id"],
          provider: "sandbox"
        })

      ctx.owner
      |> send_json(:patch, "#{ctx.admin}/doors/#{id}", %{name: "Front", status: "disabled"})
      |> json_response(200)

      undo(ctx)
      assert {:ok, %{name: "Main", status: "active"}} = Access.get_door(ctx.context, id)
      redo(ctx)
      assert {:ok, %{name: "Front", status: "disabled"}} = Access.get_door(ctx.context, id)
      undo(ctx)

      # The door itself is taken back, and cannot be made again.
      assert %{"state" => %{"redo" => nil}} = undo(ctx)
      assert {:error, :not_found} = Access.get_door(ctx.context, id)
    end

    test "the poster, the rules and an open-gym check-in from the desk go back", ctx do
      location_id = ctx.location["id"]
      poster = "#{ctx.admin}/check-in/door/#{location_id}/poster"

      ctx.owner |> send_json(:put, poster, %{enabled: true}) |> json_response(200)
      undo(ctx)
      refute Facility.get_location(ctx.context, location_id).poster_enabled
      redo(ctx)
      assert Facility.get_location(ctx.context, location_id).poster_enabled

      ctx.owner
      |> send_json(:put, "#{ctx.admin}/check-in/settings", %{open_gym_requires_package: false})
      |> json_response(200)

      undo(ctx)
      assert Facility.check_in_rules(ctx.context).open_gym_requires_package
      redo(ctx)
      refute Facility.check_in_rules(ctx.context).open_gym_requires_package

      member = user_fixture()
      {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member, :athlete)

      conn =
        send_json(ctx.owner, :post, "#{ctx.admin}/check-ins", %{
          user_id: member.id,
          location_id: location_id
        })

      assert %{"check_in" => %{"id" => id}} = json_response(conn, 201)
      assert %{"action" => "check_in.record", "label" => label} = offered(conn)
      assert is_binary(label)

      undo(ctx)
      assert Facility.get_check_in_by_id(ctx.context, id) == nil
      redo(ctx)

      assert [%{id: again}] =
               ctx.context
               |> Facility.list_check_ins(%{})
               |> Enum.filter(&(&1.user_id == member.id))

      refute again == id
      undo(ctx)
      assert Facility.get_check_in_by_id(ctx.context, again) == nil

      # The desk's «Check-in» of a member joins the same undo.
      conn =
        send_json(ctx.owner, :post, "#{ctx.admin}/check-in/members/#{member.id}", %{
          location_id: location_id
        })

      assert %{"checked_in" => %{"id" => desk_id, "kind" => "open_gym"}} =
               json_response(conn, 200)

      assert %{"action" => "check_in.member"} = offered(conn)
      undo(ctx)
      assert Facility.get_check_in_by_id(ctx.context, desk_id) == nil
      redo(ctx)

      assert [_back] =
               Enum.filter(Facility.list_check_ins(ctx.context, %{}), &(&1.user_id == member.id))
    end

    test "the NFC tag goes back off, and on again", ctx do
      location_id = ctx.location["id"]
      tag = "#{ctx.admin}/check-in/door/#{location_id}/nfc"

      ctx.owner |> send_json(:put, tag, %{enabled: true}) |> json_response(200)
      undo(ctx)
      refute Facility.get_location(ctx.context, location_id).nfc_enabled
      redo(ctx)
      assert Facility.get_location(ctx.context, location_id).nfc_enabled
    end
  end

  describe "box screens" do
    test "added, renamed and pinned go back", ctx do
      %{"screen" => %{"id" => id}} = post!(ctx, "#{ctx.admin}/box-screens", %{name: "TV 1"})

      ctx.owner
      |> send_json(:patch, "#{ctx.admin}/box-screens/#{id}", %{name: "Hall TV"})
      |> json_response(200)

      undo(ctx)
      assert BoxScreens.get(ctx.context, id).name == "TV 1"
      redo(ctx)
      assert BoxScreens.get(ctx.context, id).name == "Hall TV"

      override = "#{ctx.admin}/box-screens/#{id}/override"
      ctx.owner |> send_json(:put, override, %{view: "leaderboard"}) |> json_response(200)

      undo(ctx)
      assert BoxScreens.get(ctx.context, id).override_view == nil
      redo(ctx)
      assert BoxScreens.get(ctx.context, id).override_view == "leaderboard"

      ctx.owner |> send_json(:delete, override) |> json_response(200)
      undo(ctx)
      assert BoxScreens.get(ctx.context, id).override_view == "leaderboard"
      redo(ctx)
      assert BoxScreens.get(ctx.context, id).override_view == nil
      undo(ctx)

      ctx.other |> send_json(:put, override, %{view: "wod"}) |> json_response(200)
      assert %{"code" => "undo_conflict"} = undo(ctx, 409)
      assert BoxScreens.get(ctx.context, id).override_view == "wod"
    end

    test "a screen just added is taken back", ctx do
      %{"screen" => %{"id" => id}} = post!(ctx, "#{ctx.admin}/box-screens", %{name: "TV 2"})
      assert %{"state" => %{"redo" => nil}} = undo(ctx)
      assert BoxScreens.get(ctx.context, id) == nil
    end
  end

  test "a client's fitness card goes back to their own choice", ctx do
    coach_user = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(coach_user, :coach)
    client = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(client, :athlete)

    {:ok, _} =
      Palee.Coaching.start_relationship(%{organization_id: ctx.context.organization_id}, %{
        coach_user_id: coach_user.id,
        client_user_id: client.id,
        origin: "assigned"
      })

    ctx = %{ctx | owner: put_bearer_token(build_conn(), coach_user)}
    path = "#{ctx.staff}/clients/#{client.id}/fitness-display"

    ctx.owner |> send_json(:put, path, %{display: "none"}) |> json_response(200)
    undo(ctx)
    assert %{"override" => nil} = ctx.owner |> recycle() |> get(path) |> json_response(200)
    redo(ctx)
    assert %{"override" => "none"} = ctx.owner |> recycle() |> get(path) |> json_response(200)
  end
end
