defmodule PaleeWeb.Undo.SpacesUndoTest do
  @moduledoc """
  ADR-860 in Settings › Spaces: a space added, edited, made unavailable and
  available, the settings, room photos and cleaning points, and floor
  plans are undone and redone through the screens' own rules; a change by
  someone else in between refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures
  import Palee.TestSupport.ImageFixtures

  alias Palee.{Media, Organizations, Repo}
  alias Palee.TestSupport.MemoryObjectStore

  setup %{conn: conn} do
    MemoryObjectStore.start()

    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    staff = fn role ->
      user = if role == :owner, do: admin_fixture(), else: user_fixture()
      {:ok, _} = Organizations.ensure_legacy_membership_for_migration(user, role)
      {user, put_bearer_token(conn, user)}
    end

    {_owner_user, owner} = staff.(:owner)
    {other_user, other} = staff.(:admin)
    slug = Organizations.legacy_organization_slug()

    %{
      organization: organization,
      owner: owner,
      other: other,
      other_user: other_user,
      staff: "/api/org/#{slug}/staff"
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp get_json(ctx, path), do: ctx.owner |> recycle() |> get(path) |> json_response(200)

  defp offered(conn) do
    [value] = get_resp_header(conn, "x-palee-undo")
    value |> URI.decode() |> Jason.decode!()
  end

  defp undo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(status)

  defp redo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(status)

  defp space(ctx, body) do
    ctx.owner
    |> send_json(:post, "#{ctx.staff}/spaces", body)
    |> json_response(201)
    |> Map.fetch!("space")
  end

  defp show(ctx, id), do: ctx |> get_json("#{ctx.staff}/spaces/#{id}") |> Map.fetch!("space")

  defp listed(ctx, id) do
    ctx
    |> get_json("#{ctx.staff}/spaces?include_archived=true")
    |> Map.fetch!("spaces")
    |> Enum.find(&(&1["id"] == id))
  end

  defp ready_media(ctx, prefix) do
    body = jpeg(600, 400)

    %{"media_id" => id} =
      ctx.owner
      |> send_json(:post, "#{ctx.staff}/#{prefix}/uploads", %{
        content_type: "image/jpeg",
        byte_size: byte_size(body)
      })
      |> json_response(200)

    media = Media.get(%{organization_id: ctx.organization.id}, :tenant, id)
    :ok = MemoryObjectStore.put_object(:media_private, media.object_key, body, "image/jpeg")

    ctx.owner
    |> send_json(:post, "#{ctx.staff}/#{prefix}/uploads/#{id}/complete")
    |> json_response(200)

    id
  end

  defp future(hours),
    do:
      DateTime.utc_now()
      |> DateTime.add(2 * 86_400 + hours * 3_600, :second)
      |> DateTime.truncate(:second)

  test "a space added goes to the archive and comes back", ctx do
    conn = send_json(ctx.owner, :post, "#{ctx.staff}/spaces", %{name: "Hall A"})
    %{"space" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "space.create", "label" => "Hall A"} = offered(conn)

    undo(ctx)
    assert listed(ctx, id)["archived_at"]

    redo(ctx)
    assert is_nil(listed(ctx, id)["archived_at"])
  end

  test "an edit goes back, comes again, and is refused after someone else's", ctx do
    %{"id" => id} = space(ctx, %{name: "Hall B", description: "Mats"})

    ctx.owner
    |> send_json(:patch, "#{ctx.staff}/spaces/#{id}", %{name: "Hall B2", tasks: ["Floor"]})
    |> json_response(200)

    undo(ctx)
    assert %{"name" => "Hall B", "tasks" => [], "description" => "Mats"} = show(ctx, id)

    redo(ctx)
    assert %{"name" => "Hall B2", "tasks" => ["Floor"]} = show(ctx, id)

    ctx.other
    |> send_json(:patch, "#{ctx.staff}/spaces/#{id}", %{name: "Hall Z"})
    |> json_response(200)

    assert %{"code" => "undo_conflict", "details" => %{"by_user_id" => by}} = undo(ctx, 409)
    assert by == ctx.other_user.id
    assert show(ctx, id)["name"] == "Hall Z"
  end

  test "the settings go back", ctx do
    ctx.owner
    |> send_json(:put, "#{ctx.staff}/space-settings", %{floor_plans_in_classes: true})
    |> json_response(200)

    undo(ctx)

    assert %{"settings" => %{"floor_plans_in_classes" => false}} =
             get_json(ctx, "#{ctx.staff}/space-settings")

    redo(ctx)

    assert %{"settings" => %{"floor_plans_in_classes" => true}} =
             get_json(ctx, "#{ctx.staff}/space-settings")
  end

  test "unavailable: the window goes and comes back; a removed window returns", ctx do
    %{"id" => id} = space(ctx, %{name: "Hall C"})
    {starts, ends} = {future(1), future(3)}

    %{"unavailability" => %{"id" => window_id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.staff}/spaces/#{id}/unavailability", %{
        starts_at: starts,
        ends_at: ends,
        reason: "Floor"
      })
      |> json_response(201)

    undo(ctx)
    assert show(ctx, id)["unavailability"] == []

    redo(ctx)
    assert [%{"id" => again, "reason" => "Floor"}] = show(ctx, id)["unavailability"]
    refute again == window_id

    ctx.owner
    |> send_json(:delete, "#{ctx.staff}/spaces/#{id}/unavailability/#{again}")
    |> json_response(200)

    undo(ctx)
    assert [%{"id" => back, "reason" => "Floor"}] = show(ctx, id)["unavailability"]

    # Redo removes the window that came back.
    redo(ctx)
    assert show(ctx, id)["unavailability"] == []
    refute back == again
  end

  test "room photos and cleaning points: added, changed and ordered go back", ctx do
    %{"id" => id} = space(ctx, %{name: "Hall D"})

    add = fn caption ->
      ctx.owner
      |> send_json(:post, "#{ctx.staff}/spaces/#{id}/photos", %{
        media_id: ready_media(ctx, "space-photos"),
        caption: caption
      })
      |> json_response(201)
      |> Map.fetch!("photo")
    end

    first = add.("Front")
    _second = add.("Back")

    # The newest add is taken back, with no redo.
    assert %{"state" => %{"redo" => nil}} = undo(ctx)
    assert [%{"id" => only}] = show(ctx, id)["photos"]
    assert only == first["id"]

    ctx.owner
    |> send_json(:patch, "#{ctx.staff}/space-photos/#{first["id"]}", %{caption: "Entrance"})
    |> json_response(200)

    undo(ctx)
    assert [%{"caption" => "Front"}] = show(ctx, id)["photos"]
    redo(ctx)
    assert [%{"caption" => "Entrance"}] = show(ctx, id)["photos"]

    other = add.("Side")

    ctx.owner
    |> send_json(:put, "#{ctx.staff}/spaces/#{id}/photos/order", %{
      ids: [other["id"], first["id"]]
    })
    |> json_response(200)

    undo(ctx)
    assert Enum.map(show(ctx, id)["photos"], & &1["id"]) == [first["id"], other["id"]]
    redo(ctx)
    assert Enum.map(show(ctx, id)["photos"], & &1["id"]) == [other["id"], first["id"]]

    conn =
      send_json(ctx.owner, :post, "#{ctx.staff}/spaces/#{id}/cleaning-points", %{
        media_id: ready_media(ctx, "cleaning-photos"),
        instruction: "Mirrors"
      })

    assert %{"point" => %{"id" => point_id}} = json_response(conn, 201)
    assert %{"action" => "space.cleaning_point_add"} = offered(conn)

    ctx.owner
    |> send_json(:patch, "#{ctx.staff}/cleaning-points/#{point_id}", %{instruction: "Glass"})
    |> json_response(200)

    undo(ctx)
    assert [%{"instruction" => "Mirrors"}] = show(ctx, id)["points"]
    redo(ctx)
    assert [%{"instruction" => "Glass"}] = show(ctx, id)["points"]

    %{"point" => %{"id" => second_point}} =
      ctx.owner
      |> send_json(:post, "#{ctx.staff}/spaces/#{id}/cleaning-points", %{
        media_id: ready_media(ctx, "cleaning-photos"),
        instruction: "Bench"
      })
      |> json_response(201)

    ctx.owner
    |> send_json(:put, "#{ctx.staff}/spaces/#{id}/cleaning-points/order", %{
      ids: [second_point, point_id]
    })
    |> json_response(200)

    undo(ctx)
    assert Enum.map(show(ctx, id)["points"], & &1["id"]) == [point_id, second_point]
    redo(ctx)
    assert Enum.map(show(ctx, id)["points"], & &1["id"]) == [second_point, point_id]

    # Taking back the newest point leaves the first.
    undo(ctx)
    undo(ctx)
    assert [%{"id" => ^point_id}] = show(ctx, id)["points"]
  end

  test "a space added and then used since is not archived", ctx do
    %{"id" => id} = space(ctx, %{name: "Hall F"})

    ctx.other
    |> send_json(:post, "#{ctx.staff}/spaces/#{id}/cleaning-points", %{
      media_id: ready_media(ctx, "cleaning-photos"),
      instruction: "Rings"
    })
    |> json_response(201)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert is_nil(listed(ctx, id)["archived_at"])
  end

  test "a removed window does not come back over a newer one", ctx do
    %{"id" => id} = space(ctx, %{name: "Hall G"})
    path = "#{ctx.staff}/spaces/#{id}/unavailability"

    %{"unavailability" => %{"id" => window_id}} =
      ctx.owner
      |> send_json(:post, path, %{starts_at: future(1), ends_at: future(3), reason: "Paint"})
      |> json_response(201)

    ctx.owner |> send_json(:delete, "#{path}/#{window_id}") |> json_response(200)

    ctx.other
    |> send_json(:post, path, %{starts_at: future(2), ends_at: future(4), reason: "Event"})
    |> json_response(201)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert [%{"reason" => "Event"}] = show(ctx, id)["unavailability"]
  end

  test "floor plans: added, edited and removed (with the areas drawn on it) come back", ctx do
    media_id = ready_media(ctx, "floor-plans")

    ctx.owner
    |> send_json(:post, "#{ctx.staff}/floor-plans", %{name: "Ground", media_id: media_id})
    |> json_response(201)

    plans = fn -> ctx |> get_json("#{ctx.staff}/spaces") |> Map.fetch!("floor_plans") end

    undo(ctx)
    assert plans.() == []
    redo(ctx)
    assert [%{"id" => plan_id, "name" => "Ground"}] = plans.()

    ctx.owner
    |> send_json(:patch, "#{ctx.staff}/floor-plans/#{plan_id}", %{name: "Ground floor"})
    |> json_response(200)

    undo(ctx)
    assert [%{"name" => "Ground"}] = plans.()

    area = %{points: [[0.1, 0.1], [0.5, 0.1], [0.5, 0.4], [0.1, 0.4]]}
    %{"id" => space_id} = space(ctx, %{name: "Hall E", floor_plan_id: plan_id, area: area})

    ctx.owner
    |> send_json(:delete, "#{ctx.staff}/floor-plans/#{plan_id}")
    |> json_response(200)

    assert is_nil(show(ctx, space_id)["floor_plan_id"])

    undo(ctx)
    assert [%{"id" => back_id, "name" => "Ground"}] = plans.()

    assert %{"floor_plan_id" => ^back_id, "area" => %{"points" => [_, _, _, _]}} =
             show(ctx, space_id)

    redo(ctx)
    assert plans.() == []
    assert is_nil(show(ctx, space_id)["floor_plan_id"])
  end
end
