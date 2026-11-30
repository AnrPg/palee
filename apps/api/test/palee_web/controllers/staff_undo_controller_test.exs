defmodule PaleeWeb.StaffUndoControllerTest do
  @moduledoc """
  ADR-860: a staff action offers an undo in `x-palee-undo`; «Αναίρεση» and
  «Επανάληψη» take it back and do it again through the same rules; someone
  else's change in between refuses the undo and names them; a money action
  on top locks undo until passed over; each person reaches only their own.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{ActivityLog, Organizations, Repo, Undo}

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
      owner_user: owner_user,
      other: other,
      other_user: other_user,
      context: context,
      staff: "/api/org/#{slug}/staff"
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

  defp space(ctx, name) do
    ctx.owner
    |> send_json(:post, "#{ctx.staff}/spaces", %{name: name})
    |> json_response(201)
    |> Map.fetch!("space")
  end

  defp archived_at(ctx, id) do
    ctx.owner
    |> recycle()
    |> get("#{ctx.staff}/spaces")
    |> json_response(200)
    |> Map.fetch!("spaces")
    |> Enum.find(&(&1["id"] == id))
    |> case do
      nil -> :gone
      space -> space["archived_at"]
    end
  end

  test "archive a space, undo it, redo it: the header, the state and the log", ctx do
    space = space(ctx, "Hall A")

    conn = send_json(ctx.owner, :post, "#{ctx.staff}/spaces/#{space["id"]}/archive")
    assert json_response(conn, 200)

    assert %{"action" => "space.archive", "kind" => "reversible", "label" => "Hall A"} =
             offered(conn)

    assert %{
             "state" => %{
               "undo" => %{"action" => "space.archive"},
               "redo" => nil,
               "finance" => nil
             }
           } =
             ctx.owner |> recycle() |> get("#{ctx.staff}/undo") |> json_response(200)

    assert %{
             "done" => %{"action" => "space.archive"},
             "state" => %{"redo" => %{"label" => "Hall A"}}
           } =
             ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(200)

    assert archived_at(ctx, space["id"]) in [nil, :gone]

    # The undo itself offers nothing new.
    undo_conn = send_json(ctx.owner, :post, "#{ctx.staff}/redo")

    assert %{"state" => %{"undo" => %{"action" => "space.archive"}}} =
             json_response(undo_conn, 200)

    assert get_resp_header(undo_conn, "x-palee-undo") == []

    actions =
      ctx.context
      |> ActivityLog.list(%{})
      |> then(fn {:ok, %{entries: entries}} -> Enum.map(entries, & &1.action) end)

    assert "undo.undo" in actions
    assert "undo.redo" in actions
  end

  test "someone else's change in between refuses the undo and names them", ctx do
    space = space(ctx, "Hall B")

    send_json(ctx.owner, :post, "#{ctx.staff}/spaces/#{space["id"]}/archive")
    |> json_response(200)

    # Another admin brings it back.
    ctx.other
    |> send_json(:post, "#{ctx.staff}/spaces/#{space["id"]}/restore")
    |> json_response(200)

    assert %{"code" => "undo_conflict", "details" => details} =
             ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(409)

    assert details["by_user_id"] == ctx.other_user.id
    assert details["by_action"] == "space.restore"
    # The row is gone for good: undo reaches the action before it (adding the space).
    assert %{"state" => %{"undo" => %{"action" => "space.create"}}} =
             ctx.owner |> recycle() |> get("#{ctx.staff}/undo") |> json_response(200)
  end

  test "each person undoes only their own actions; a new action ends the redo", ctx do
    space = space(ctx, "Hall C")

    send_json(ctx.owner, :post, "#{ctx.staff}/spaces/#{space["id"]}/archive")
    |> json_response(200)

    assert %{"code" => "nothing_to_undo"} =
             ctx.other |> send_json(:post, "#{ctx.staff}/undo") |> json_response(422)

    ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(200)

    assert %{"state" => %{"redo" => %{}}} =
             ctx.owner |> recycle() |> get("#{ctx.staff}/undo") |> json_response(200)

    _another = space(ctx, "Hall D")

    assert %{"state" => %{"redo" => nil}} =
             ctx.owner |> recycle() |> get("#{ctx.staff}/undo") |> json_response(200)
  end

  test "a money action on top locks undo; skip_finance reaches the one before", ctx do
    space = space(ctx, "Hall E")

    send_json(ctx.owner, :post, "#{ctx.staff}/spaces/#{space["id"]}/archive")
    |> json_response(200)

    {:ok, _finance} =
      Undo.record(ctx.context, %{action: "payment.record", kind: "finance", subject: %{}})

    assert %{
             "code" => "finance_locked",
             "details" => %{"entry" => %{"action" => "payment.record"}}
           } =
             ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(409)

    assert %{"done" => %{"action" => "space.archive"}, "state" => %{"finance" => nil}} =
             ctx.owner
             |> send_json(:post, "#{ctx.staff}/undo", %{skip_finance: true})
             |> json_response(200)
  end

  test "coach notes: an edit and a delete come back", ctx do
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
    notes = "#{ctx.staff}/clients/#{client.id}/coach-notes"

    %{"note" => %{"id" => id}} =
      ctx.owner |> send_json(:post, notes, %{body: "Knee pain"}) |> json_response(201)

    ctx.owner
    |> send_json(:patch, "#{ctx.staff}/coach-notes/#{id}", %{body: "Knee better"})
    |> json_response(200)

    ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(200)

    assert [%{"body" => "Knee pain"}] =
             ctx.owner |> recycle() |> get(notes) |> json_response(200) |> Map.fetch!("notes")

    conn = send_json(ctx.owner, :delete, "#{ctx.staff}/coach-notes/#{id}")
    assert response(conn, 204)
    assert %{"action" => "coach_note.delete"} = offered(conn)

    ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(200)

    assert [%{"id" => new_id, "body" => "Knee pain"}] =
             ctx.owner |> recycle() |> get(notes) |> json_response(200) |> Map.fetch!("notes")

    # Redo deletes the note that came back.
    ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(200)
    assert [] = ctx.owner |> recycle() |> get(notes) |> json_response(200) |> Map.fetch!("notes")
    refute new_id == id
  end
end
