defmodule PaleeWeb.BoxRelationControllerTest do
  @moduledoc """
  ADR-871: the relation with a box over HTTP. The person reads and changes
  theirs (`/api/me/box-relations`); the box's staff answer the requests
  (`/api/org/<slug>/admin/relation-requests`).
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Finance, Organizations}

  setup do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    owner = admin_fixture()
    coach = user_fixture()
    client = user_fixture()

    {:ok, organization} =
      Organizations.create_organization(%{
        name: "Relation Box #{System.unique_integer([:positive])}"
      })

    add_tenant_member(organization, owner, :owner)
    add_tenant_member(organization, coach, :coach)
    add_tenant_member(organization, client, :member)
    {:ok, context} = Organizations.resolve_tenant_context(owner, organization.slug)

    {:ok, _package} =
      Finance.create_package(context, %{
        code: "online-#{System.unique_integer([:positive])}",
        name: "Online",
        family: "hybrid",
        billing_period: "monthly",
        params: %{
          "entitlement_version" => 1,
          "channels" => ["personal_programming"],
          "capabilities" => ["execute_assigned_workouts"]
        }
      })

    %{
      owner: owner,
      coach: coach,
      client: client,
      organization: organization,
      slug: organization.slug
    }
  end

  defp add_tenant_member(organization, user, role) do
    {:ok, membership} =
      Organizations.add_membership(%{
        organization_id: organization.id,
        user_id: user.id,
        role: role,
        status: :active,
        joined_at: DateTime.utc_now()
      })

    membership
  end

  defp as(user), do: build_conn() |> put_bearer_token(user)

  defp post_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(body))
  end

  test "the person asks, the staff accept, the relation changes", ctx do
    assert %{"boxes" => [box]} =
             ctx.client |> as() |> get("/api/me/box-relations") |> json_response(200)

    assert box["organization"]["slug"] == ctx.slug
    assert box["relation"] == "member"
    assert box["offers_online"] == true
    assert box["request"] == nil

    assert %{"outcome" => "requested", "box" => %{"request" => %{"status" => "requested"}}} =
             ctx.client
             |> as()
             |> post_json("/api/me/box-relations/#{ctx.slug}", %{relation: "both"})
             |> json_response(200)

    admin = "/api/org/#{ctx.slug}/admin/relation-requests"

    # A coach without manage_memberships does not see them.
    ctx.coach |> as() |> get(admin) |> json_response(403)

    assert %{"requests" => [request]} = ctx.owner |> as() |> get(admin) |> json_response(200)
    assert request["to_relation"] == "both"
    assert request["person"]["id"] == ctx.client.id

    assert %{"request" => %{"status" => "applied"}} =
             ctx.owner
             |> as()
             |> post_json("#{admin}/#{request["id"]}/accept", %{})
             |> json_response(200)

    assert Organizations.member_roles(ctx.organization.id, ctx.client.id) == [:member, :athlete]

    assert %{"code" => "box_relation_request_closed"} =
             ctx.owner
             |> as()
             |> post_json("#{admin}/#{request["id"]}/decline", %{})
             |> json_response(409)
  end

  test "the person withdraws their request", ctx do
    path = "/api/me/box-relations/#{ctx.slug}"
    ctx.client |> as() |> post_json(path, %{relation: "athlete"}) |> json_response(200)

    assert %{"code" => "box_relation_request_open"} =
             ctx.client |> as() |> post_json(path, %{relation: "both"}) |> json_response(409)

    assert %{"box" => %{"request" => nil}} =
             ctx.client |> as() |> post_json("#{path}/cancel", %{}) |> json_response(200)
  end

  test "a wrong relation or someone else's box is refused", ctx do
    assert ctx.client
           |> as()
           |> post_json("/api/me/box-relations/#{ctx.slug}", %{relation: "owner"})
           |> json_response(422)

    stranger = user_fixture()

    assert stranger
           |> as()
           |> post_json("/api/me/box-relations/#{ctx.slug}", %{relation: "athlete"})
           |> json_response(404)
  end
end
