defmodule PaleeWeb.Undo.FinanceSettingsUndoTest do
  @moduledoc """
  ADR-860: the finance-area settings that move no money («Ποιος βλέπει τα
  πακέτα», the featured package) are undone and redone like any other
  staff action; someone else's change in between refuses the undo. Every
  other money key stays a finance action.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Finance, Organizations}
  alias Palee.Application.Undo.FinanceSettings
  alias PaleeWeb.RouteUndo

  setup do
    owner = admin_fixture(%{nickname: "undo_fin_owner"})
    other = admin_fixture(%{nickname: "undo_fin_other"})
    member = user_fixture(%{role: :member, nickname: "undo_fin_member"})
    desk = user_fixture(%{nickname: "undo_fin_desk"})

    {:ok, organization} =
      Organizations.create_organization(%{
        name: "Undo finance #{System.unique_integer([:positive])}"
      })

    add_tenant_member(organization, owner, :owner)
    add_tenant_member(organization, other, :admin)
    add_tenant_member(organization, member, :member)
    add_tenant_member(organization, desk, :front_desk)
    {:ok, context} = Organizations.resolve_tenant_context(owner, organization.slug)

    {:ok, package} =
      Finance.create_package(context, %{
        name: "Unlimited",
        family: "unlimited",
        billing_period: "monthly",
        base_price_cents: 7_900
      })

    %{
      owner: owner,
      other: other,
      member: member,
      desk: desk,
      context: context,
      package: package,
      slug: organization.slug
    }
  end

  defp request(ctx, user, method, path, body \\ %{}) do
    build_conn()
    |> put_bearer_token(user)
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, "/api/org/#{ctx.slug}#{path}", Jason.encode!(body))
  end

  defp admin(ctx, method, path, body \\ %{}),
    do: request(ctx, ctx.owner, method, "/admin#{path}", body)

  defp offered(conn) do
    [value] = get_resp_header(conn, "x-palee-undo")
    value |> URI.decode() |> Jason.decode!()
  end

  defp undo(ctx), do: request(ctx, ctx.owner, :post, "/staff/undo")
  defp redo(ctx), do: request(ctx, ctx.owner, :post, "/staff/redo")

  defp settings(ctx), do: ctx |> admin(:get, "/package-audience") |> json_response(200)

  test "the package audience keys are reversible, the rest of money is not" do
    for key <- ~w(package_audience.update package_audience.featured_update
                  package_audience.package_update package_audience.exception_add
                  package_audience.exception_remove) do
      assert RouteUndo.class(key) == :reversible, key
    end

    for key <- ~w(package.update package.create package.retire pay_rule.update
                  card_surcharge.update promotion.create season.update) do
      assert RouteUndo.class(key) == :finance, key
    end
  end

  test "«Ποιος βλέπει τα πακέτα» for the box: undo and redo", ctx do
    conn = admin(ctx, :put, "/package-audience", %{audience: "none"})
    assert %{"audience" => "none"} = json_response(conn, 200)
    assert %{"action" => "package_audience.update", "kind" => "reversible"} = offered(conn)

    assert %{"done" => %{"action" => "package_audience.update"}} =
             ctx |> undo() |> json_response(200)

    assert %{"audience" => "all"} = settings(ctx)

    assert ctx |> redo() |> json_response(200)
    assert %{"audience" => "none"} = settings(ctx)
  end

  test "someone else's change in between refuses the undo", ctx do
    admin(ctx, :put, "/package-audience", %{audience: "own"}) |> json_response(200)

    request(ctx, ctx.other, :put, "/admin/package-audience", %{audience: "none"})
    |> json_response(200)

    assert ctx |> undo() |> json_response(409)
    assert %{"audience" => "none"} = settings(ctx)
  end

  test "the featured package: undo and redo, labelled with its name", ctx do
    conn = admin(ctx, :put, "/package-audience/featured", %{package_id: ctx.package.id})
    assert json_response(conn, 200)
    assert %{"label" => "Unlimited"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert %{"featured_package_id" => nil} = settings(ctx)

    ctx |> redo() |> json_response(200)
    assert settings(ctx)["featured_package_id"] == ctx.package.id
  end

  test "the featured package: someone else's change in between refuses the undo", ctx do
    admin(ctx, :put, "/package-audience/featured", %{package_id: ctx.package.id})
    |> json_response(200)

    request(ctx, ctx.other, :put, "/admin/package-audience/featured", %{package_id: nil})
    |> json_response(200)

    assert ctx |> undo() |> json_response(409)
    assert %{"featured_package_id" => nil} = settings(ctx)
  end

  test "a front desk whose manage_packages was withdrawn cannot undo", ctx do
    {:ok, _grants} = Organizations.set_role_grants(ctx.context, :front_desk, ["manage_packages"])

    request(ctx, ctx.desk, :put, "/admin/package-audience", %{audience: "none"})
    |> json_response(200)

    {:ok, _grants} = Organizations.set_role_grants(ctx.context, :front_desk, [])

    assert %{"details" => %{"reason" => "forbidden"}} =
             ctx |> request(ctx.desk, :post, "/staff/undo") |> json_response(409)

    assert %{"audience" => "none"} = settings(ctx)

    # The area refuses on its own too, whatever the engine checked.
    {:ok, desk_context} = Organizations.resolve_tenant_context(ctx.desk, ctx.slug)
    args = %{"value" => "all", "expect" => "none"}

    assert {:error, :forbidden} =
             FinanceSettings.run("package_audience.set_box", args, desk_context)

    assert {:ok, %{}} = FinanceSettings.run("package_audience.set_box", args, ctx.context)
  end

  test "a package's own audience: undo, redo and a conflict", ctx do
    path = "/package-audience/packages/#{ctx.package.id}"
    conn = admin(ctx, :put, path, %{audience: "none"})
    assert %{"audience" => "none"} = json_response(conn, 200)
    assert %{"label" => "Unlimited"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert Finance.package_audience(context(ctx)).policy.packages == %{}

    ctx |> redo() |> json_response(200)
    assert Finance.package_audience(context(ctx)).policy.packages == %{ctx.package.id => "none"}

    request(ctx, ctx.other, :put, "/admin#{path}", %{audience: "own"}) |> json_response(200)
    assert ctx |> undo() |> json_response(409)
  end

  test "a person exception added and removed: undo and redo", ctx do
    conn =
      admin(ctx, :post, "/package-audience/exceptions", %{
        user_id: ctx.member.id,
        effect: "hide"
      })

    assert [%{"effect" => "hide", "id" => id}] = json_response(conn, 200)["exceptions"]
    assert %{"action" => "package_audience.exception_add", "label" => label} = offered(conn)
    assert is_binary(label)

    ctx |> undo() |> json_response(200)
    assert %{"exceptions" => []} = settings(ctx)

    ctx |> redo() |> json_response(200)
    assert [%{"effect" => "hide", "id" => again}] = settings(ctx)["exceptions"]
    assert again != id

    # Removing it, then taking that back, brings the same exception back.
    conn = admin(ctx, :delete, "/package-audience/exceptions/#{again}")
    assert %{"exceptions" => []} = json_response(conn, 200)
    assert %{"action" => "package_audience.exception_remove"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert [%{"effect" => "hide", "person" => %{"id" => member_id}}] = settings(ctx)["exceptions"]
    assert member_id == ctx.member.id

    ctx |> redo() |> json_response(200)
    assert %{"exceptions" => []} = settings(ctx)
  end

  test "an exception changed from hide to show goes back to hide; a change since refuses", ctx do
    body = %{user_id: ctx.member.id, effect: "hide", package_id: ctx.package.id}
    admin(ctx, :post, "/package-audience/exceptions", body) |> json_response(200)

    admin(ctx, :post, "/package-audience/exceptions", %{body | effect: "show"})
    |> json_response(200)

    ctx |> undo() |> json_response(200)
    assert [%{"effect" => "hide"}] = settings(ctx)["exceptions"]

    request(ctx, ctx.other, :post, "/admin/package-audience/exceptions", %{body | effect: "show"})
    |> json_response(200)

    assert ctx |> redo() |> json_response(409)
    assert [%{"effect" => "show"}] = settings(ctx)["exceptions"]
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

  defp context(ctx) do
    {:ok, context} = Organizations.resolve_tenant_context(ctx.owner, ctx.slug)
    context
  end
end
