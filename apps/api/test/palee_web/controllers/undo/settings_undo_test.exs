defmodule PaleeWeb.Undo.SettingsUndoTest do
  @moduledoc """
  ADR-860 in the box's settings, website and public profile: each save
  offers an undo that writes the previous values back, a redo that writes
  them again, and a conflict when someone changed the same fields since.
  Secrets (the AI key) offer nothing.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.Application.{PublishBoxPublicProfile, UpdateBoxPublicProfile}
  alias Palee.{Organizations, Repo}

  setup do
    owner = admin_fixture()
    other = user_fixture()

    {:ok, organization} =
      Organizations.create_organization(%{name: "Undo Box #{System.unique_integer([:positive])}"})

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

    {:ok, context} = Organizations.resolve_tenant_context(owner, organization.slug)

    on_exit(fn -> Application.delete_env(:palee, :box_site_sandbox_dns) end)

    %{
      owner: put_bearer_token(build_conn(), owner),
      other: put_bearer_token(build_conn(), other),
      context: context,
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

  defp capacity(ctx),
    do: get_json(ctx.owner, "#{ctx.admin}/settings")["scheduling"]["default_capacity"]

  defp site(ctx), do: get_json(ctx.owner, "#{ctx.admin}/site")["settings"]

  defp profile(ctx), do: get_json(ctx.owner, "#{ctx.admin}/public-profile")["profile"]

  # ── Box settings ──────────────────────────────────────────────────────

  describe "settings" do
    test "a settings save comes back, again, and refuses after someone else's change", ctx do
      before = capacity(ctx)
      body = %{scheduling: %{default_capacity: before + 7}}
      conn = send_json(ctx.owner, :patch, "#{ctx.admin}/settings", body)
      assert json_response(conn, 200)
      assert %{"action" => "settings.update", "kind" => "reversible"} = offered(conn)

      undo(ctx)
      assert capacity(ctx) == before
      redo(ctx)
      assert capacity(ctx) == before + 7

      ctx.other
      |> send_json(:patch, "#{ctx.admin}/settings", %{scheduling: %{default_capacity: 3}})
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = conflict(ctx)
      assert capacity(ctx) == 3
    end

    test "ADR-890: showing the client count comes back off, and on again", ctx do
      shown = fn ->
        get_json(ctx.owner, "#{ctx.admin}/settings")["public_page"]["show_member_count"]
      end

      body = %{public_page: %{show_member_count: true}}
      conn = send_json(ctx.owner, :patch, "#{ctx.admin}/settings", body)
      assert json_response(conn, 200)
      assert %{"action" => "settings.update", "kind" => "reversible"} = offered(conn)

      undo(ctx)
      refute shown.()
      redo(ctx)
      assert shown.()
    end

    test "a confirmed time zone that replaced another goes back", ctx do
      zone = fn -> get_json(ctx.owner, "#{ctx.admin}/settings")["time_zone"]["timezone"] end
      path = "#{ctx.admin}/settings/time-zone"

      # The first confirmation replaces a guess: nothing to go back to.
      conn = send_json(ctx.owner, :put, path, %{timezone: "Europe/Athens", source: "confirmed"})
      assert json_response(conn, 200)
      assert offered(conn) == nil

      conn = send_json(ctx.owner, :put, path, %{timezone: "Europe/Berlin", source: "confirmed"})
      assert %{"action" => "settings.time_zone", "label" => "Europe/Berlin"} = offered(conn)

      undo(ctx)
      assert zone.() == "Europe/Athens"
      redo(ctx)
      assert zone.() == "Europe/Berlin"
    end

    test "the AI model comes back; a key save offers nothing", ctx do
      path = "#{ctx.admin}/ai-settings"
      model = fn -> get_json(ctx.owner, path)["ai_settings"]["model"] end

      conn = send_json(ctx.owner, :put, path, %{model: "claude-test-1"})
      assert %{"action" => "settings.ai"} = offered(conn)
      undo(ctx)
      assert model.() == nil
      redo(ctx)
      assert model.() == "claude-test-1"

      conn = send_json(ctx.owner, :put, path, %{api_key: String.duplicate("k", 30)})
      assert json_response(conn, 200)
      assert offered(conn) == nil
    end

    test "a skipped step and the hidden checklist come back", ctx do
      path = "#{ctx.admin}/onboarding"
      step = fn id -> Enum.find(get_json(ctx.owner, path)["steps"], &(&1["id"] == id)) end

      conn = send_json(ctx.owner, :patch, path, %{action: "skip", step: "workout"})
      assert %{"action" => "settings.onboarding", "label" => "workout"} = offered(conn)
      undo(ctx)
      assert %{"skipped" => false} = step.("workout")
      redo(ctx)
      assert %{"skipped" => true} = step.("workout")

      conn = send_json(ctx.owner, :patch, path, %{action: "dismiss"})
      assert offered(conn)
      undo(ctx)
      assert %{"dismissed" => false} = get_json(ctx.owner, path)

      # Completing the time-zone step also confirms the zone: no way back.
      conn = send_json(ctx.owner, :patch, path, %{action: "complete", step: "timezone"})
      assert json_response(conn, 200)
      assert offered(conn) == nil
    end
  end

  # ── Website ───────────────────────────────────────────────────────────

  describe "website" do
    defp lock(ctx), do: site(ctx)["lock_version"]

    test "an edit comes back (the draft too) and refuses after someone else's change", ctx do
      conn =
        send_json(ctx.owner, :put, "#{ctx.admin}/site", %{
          lock_version: lock(ctx),
          forms_enabled: false,
          template: "stories"
        })

      assert %{"action" => "website.update"} = offered(conn)
      assert %{"forms_enabled" => false, "draft" => %{"template" => "stories"}} = site(ctx)

      undo(ctx)
      assert %{"forms_enabled" => true, "draft" => nil} = site(ctx)
      redo(ctx)
      assert %{"forms_enabled" => false, "draft" => %{"template" => "stories"}} = site(ctx)

      ctx.other
      |> send_json(:put, "#{ctx.admin}/site", %{lock_version: lock(ctx), forms_enabled: true})
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = conflict(ctx)
    end

    test "a thrown-away draft comes back", ctx do
      ctx.owner
      |> send_json(:put, "#{ctx.admin}/site", %{lock_version: lock(ctx), palette: "navy"})
      |> json_response(200)

      conn = ctx.owner |> recycle() |> delete("#{ctx.admin}/site/draft")
      assert %{"action" => "website.draft_discard"} = offered(conn)
      assert site(ctx)["draft"] == nil

      undo(ctx)
      assert %{"draft" => %{"palette" => "navy"}} = site(ctx)
      redo(ctx)
      assert site(ctx)["draft"] == nil
    end

    test "the primary domain goes back to the host it was", ctx do
      base = "www.undo#{System.unique_integer([:positive])}.test"

      add = fn host ->
        ctx.owner |> send_json(:post, "#{ctx.admin}/site/domains", %{host: host})
      end

      %{"domain" => %{"id" => first}} = base |> add.() |> json_response(201)
      %{"domain" => %{"id" => second}} = ("shop." <> base) |> add.() |> json_response(201)

      primary = fn ->
        get_json(ctx.owner, "#{ctx.admin}/site")["domains"]
        |> Enum.find(& &1["primary"])
        |> Map.get("id")
      end

      conn = send_json(ctx.owner, :put, "#{ctx.admin}/site/domains/#{second}/primary")
      assert %{"action" => "website.domain_primary"} = offered(conn)
      undo(ctx)
      assert primary.() == first
      redo(ctx)
      assert primary.() == second
    end
  end

  # ── Public profile ───────────────────────────────────────────────────

  describe "public profile" do
    setup ctx do
      {:ok, profile} =
        UpdateBoxPublicProfile.call(ctx.context, %{
          "about" => "Box",
          "disciplines" => ["crossfit"]
        })

      {:ok, _profile} =
        PublishBoxPublicProfile.publish(ctx.context, %{"lock_version" => profile.lock_version})

      :ok
    end

    test "a draft edit comes back and refuses after someone else's change", ctx do
      conn = send_json(ctx.owner, :put, "#{ctx.admin}/public-profile", %{about: "Our box"})
      assert %{"action" => "public_profile.update"} = offered(conn)
      undo(ctx)
      assert profile(ctx)["about"] == "Box"
      redo(ctx)
      assert profile(ctx)["about"] == "Our box"

      ctx.other
      |> send_json(:put, "#{ctx.admin}/public-profile", %{about: "Theirs"})
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = conflict(ctx)
    end

    test "hiding the page and publishing it from hidden go back", ctx do
      conn = send_json(ctx.owner, :post, "#{ctx.admin}/public-profile/unpublish")
      assert %{"action" => "public_profile.unpublish"} = offered(conn)
      undo(ctx)
      assert profile(ctx)["published"] == true
      redo(ctx)
      assert profile(ctx)["published"] == false

      conn = send_json(ctx.owner, :post, "#{ctx.admin}/public-profile/publish")
      assert %{"action" => "public_profile.publish"} = offered(conn)
      undo(ctx)
      assert profile(ctx)["published"] == false
    end

    test "a republish of a changed draft offers nothing", ctx do
      ctx.owner
      |> send_json(:put, "#{ctx.admin}/public-profile", %{about: "New"})
      |> json_response(200)

      conn = send_json(ctx.owner, :post, "#{ctx.admin}/public-profile/publish")
      assert json_response(conn, 200)
      assert offered(conn) == nil
    end
  end
end
