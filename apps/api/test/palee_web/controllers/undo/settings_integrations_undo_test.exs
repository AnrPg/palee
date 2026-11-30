defmodule PaleeWeb.Undo.SettingsIntegrationsUndoTest do
  @moduledoc """
  ADR-860 in the box's integrations and messaging: a webhook endpoint's
  fields, the SMS/Viber connection's plain settings, the box's wording of a
  message and an automation recipe come back with «Αναίρεση» and go again
  with «Επανάληψη». A save that carries a secret offers nothing.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Organizations, Repo}

  setup do
    owner = admin_fixture()
    other = user_fixture()

    {:ok, organization} =
      Organizations.create_organization(%{
        name: "Undo Hooks #{System.unique_integer([:positive])}"
      })

    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    for {user, role} <- [{owner, :owner}, {other, :admin}] do
      {:ok, _membership} =
        Organizations.add_membership(%{
          organization_id: organization.id,
          user_id: user.id,
          role: role,
          status: :active,
          joined_at: DateTime.utc_now()
        })
    end

    %{
      owner: put_bearer_token(build_conn(), owner),
      other: put_bearer_token(build_conn(), other),
      admin: "/api/org/#{organization.slug}/admin",
      staff: "/api/org/#{organization.slug}/staff"
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp get_json(conn, path), do: conn |> recycle() |> get(path) |> json_response(200)

  defp offered(conn) do
    case get_resp_header(conn, "x-palee-undo") do
      [value] -> value |> URI.decode() |> Jason.decode!()
      [] -> nil
    end
  end

  defp undo(ctx), do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(200)
  defp redo(ctx), do: ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(200)

  defp conflict(ctx),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(409)

  defp endpoint(ctx, id),
    do:
      get_json(ctx.owner, "#{ctx.admin}/integrations/webhooks")
      |> Map.fetch!("webhooks")
      |> Enum.find(&(&1["id"] == id))

  defp connection(ctx), do: get_json(ctx.owner, "#{ctx.admin}/channels/settings")["connection"]

  defp template(ctx, key) do
    get_json(ctx.owner, "#{ctx.admin}/channels/templates")["templates"]
    |> Enum.find(&(&1["key"] == key))
    |> Map.fetch!("custom")
    |> Enum.find(&(&1["locale"] == "el"))
  end

  defp recipe(ctx, key),
    do:
      get_json(ctx.owner, "#{ctx.admin}/automations")["recipes"] |> Enum.find(&(&1["key"] == key))

  test "a webhook's change comes back, and refuses after someone else's change", ctx do
    path = "#{ctx.admin}/integrations/webhooks"

    conn =
      send_json(ctx.owner, :post, path, %{
        url: "https://hooks.example.com/catch/123/tok3nSecret",
        events: ["booking.created"]
      })

    %{"endpoint" => %{"id" => id}} = json_response(conn, 201)
    # Creating one makes a signing secret: not undone.
    assert offered(conn) == nil

    # Without a description the label is the host only: never the path (a token).
    conn = send_json(ctx.owner, :patch, "#{path}/#{id}", %{status: "disabled"})
    assert %{"action" => "integration.webhook_update", "label" => label} = offered(conn)
    assert label == "hooks.example.com"
    refute label =~ "tok3n"
    undo(ctx)
    assert %{"status" => "active"} = endpoint(ctx, id)

    conn =
      send_json(ctx.owner, :patch, "#{path}/#{id}", %{description: "CRM", status: "disabled"})

    assert %{"label" => "CRM"} = offered(conn)

    undo(ctx)
    assert %{"description" => nil, "status" => "active"} = endpoint(ctx, id)
    redo(ctx)
    assert %{"description" => "CRM", "status" => "disabled"} = endpoint(ctx, id)

    ctx.other
    |> send_json(:patch, "#{ctx.admin}/integrations/webhooks/#{id}", %{description: "ERP"})
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = conflict(ctx)
  end

  test "a webhook's new address is like a rotated secret: nothing is offered", ctx do
    path = "#{ctx.admin}/integrations/webhooks"

    %{"endpoint" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, path, %{url: "https://hooks.example.com/a", events: ["booking.created"]})
      |> json_response(201)

    conn =
      send_json(ctx.owner, :patch, "#{path}/#{id}", %{
        url: "https://hooks.example.com/b/tok3n",
        description: "New"
      })

    assert json_response(conn, 200)
    assert offered(conn) == nil
  end

  test "the connection's quiet hours come back; a save with the secret offers nothing", ctx do
    conn =
      send_json(ctx.owner, :put, "#{ctx.admin}/channels/settings", %{
        provider: "sandbox",
        account_mode: "own",
        secret: "sandbox-secret",
        channels: ["sms"],
        monthly_budget_cents: 500,
        quiet_start: "22:00",
        quiet_end: "08:00"
      })

    assert json_response(conn, 200)
    assert offered(conn) == nil

    conn =
      send_json(ctx.owner, :put, "#{ctx.admin}/channels/settings", %{
        provider: "sandbox",
        account_mode: "own",
        quiet_start: "21:00",
        quiet_end: "07:00",
        monthly_budget_cents: 900
      })

    assert json_response(conn, 200)
    assert %{"action" => "channel.settings_save"} = offered(conn)

    undo(ctx)

    assert %{"quiet_start" => "22:00", "quiet_end" => "08:00", "monthly_budget_cents" => 500} =
             connection(ctx)

    redo(ctx)
    assert %{"quiet_start" => "21:00", "monthly_budget_cents" => 900} = connection(ctx)
  end

  test "a message's wording: saved, deleted, and back", ctx do
    path = "#{ctx.admin}/channels/templates/class_cancelled"

    conn = send_json(ctx.owner, :put, path, %{locale: "el", body: "{{box}}: Ακύρωση {{class}}"})
    assert %{"action" => "channel.template_save", "label" => "class_cancelled"} = offered(conn)
    undo(ctx)
    assert template(ctx, "class_cancelled") == nil
    redo(ctx)
    assert %{"body" => "{{box}}: Ακύρωση {{class}}"} = template(ctx, "class_cancelled")

    conn = ctx.owner |> recycle() |> delete("#{path}?locale=el")
    assert response(conn, 204)
    assert %{"action" => "channel.template_delete"} = offered(conn)
    undo(ctx)
    assert %{"body" => "{{box}}: Ακύρωση {{class}}"} = template(ctx, "class_cancelled")

    ctx.other |> send_json(:put, path, %{locale: "el", body: "Άλλο"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = conflict(ctx)
  end

  test "an automation's switch and text come back", ctx do
    path = "#{ctx.admin}/automations/welcome"

    conn = send_json(ctx.owner, :patch, path, %{enabled: true, subject: "Hello {first_name}"})
    assert %{"action" => "automation.update", "label" => "welcome"} = offered(conn)

    undo(ctx)
    assert %{"enabled" => false, "subject" => nil} = recipe(ctx, "welcome")
    redo(ctx)
    assert %{"enabled" => true, "subject" => "Hello {first_name}"} = recipe(ctx, "welcome")
  end
end
