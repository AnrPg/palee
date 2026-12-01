defmodule PaleeWeb.PackageDeleteCopyControllerTest do
  # ADR-930: the staff routes for deleting and copying a package.
  use PaleeWeb.ConnCase, async: false

  alias Palee.{ActivityLog, Finance, Organizations}

  import Palee.TestFixtures

  defp tenant_fixture(user, name) do
    {:ok, organization} =
      Organizations.create_organization(%{name: "#{name} #{System.unique_integer([:positive])}"})

    add_tenant_member(organization, user, :owner)
    {:ok, context} = Organizations.resolve_tenant_context(user, organization.slug)
    {organization, context}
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

  defp package!(context, name) do
    {:ok, package} =
      Finance.create_package(context, %{
        name: name,
        package_type: "membership",
        billing_period: "monthly",
        base_price_cents: 4_000
      })

    package
  end

  test "a package with a holder is not deleted and the answer says who", %{conn: conn} do
    admin = admin_fixture()
    member = user_fixture(%{role: :member, nickname: "holder_of_kept"})
    {organization, context} = tenant_fixture(admin, "Delete Tenant")
    add_tenant_member(organization, member, :member)
    package = package!(context, "Kept")

    {:ok, membership} =
      Finance.upsert_membership(context, member.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "admin_created"
      })

    {:ok, _subscription} = Finance.assign_package(context, membership.id, package.id, %{})
    base = "/api/org/#{organization.slug}/admin/finance/packages/#{package.id}"

    usage =
      conn
      |> put_bearer_token(admin)
      |> get(base <> "/usage")
      |> json_response(200)
      |> Map.fetch!("usage")

    refute usage["deletable"]
    assert usage["current_count"] == 1
    assert [%{"nickname" => "holder_of_kept"}] = usage["current_people"]

    refused =
      build_conn()
      |> put_bearer_token(admin)
      |> delete(base)
      |> json_response(409)

    assert refused["code"] == "package_in_use"
    assert refused["usage"]["current_count"] == 1
  end

  test "an unused package is deleted and the activity log names it", %{conn: conn} do
    admin = admin_fixture()
    {organization, context} = tenant_fixture(admin, "Delete Free Tenant")
    package = package!(context, "Never sold")

    deleted =
      conn
      |> put_bearer_token(admin)
      |> delete("/api/org/#{organization.slug}/admin/finance/packages/#{package.id}")
      |> json_response(200)

    assert deleted["deleted"]["name"] == "Never sold"
    assert is_nil(Finance.get_package(context, package.id))

    assert {:ok, %{entries: entries}} = ActivityLog.list(context, %{})

    assert Enum.any?(
             entries,
             &(&1.action == "package.delete" and &1.subject_label == "Never sold")
           )
  end

  test "a copy is a new package with its own code", %{conn: conn} do
    admin = admin_fixture()
    {organization, context} = tenant_fixture(admin, "Copy Tenant")
    original = package!(context, "Original")

    copy =
      conn
      |> put_bearer_token(admin)
      |> post("/api/org/#{organization.slug}/admin/finance/packages/#{original.id}/copy", %{
        name: "Original (αντίγραφο)",
        package_type: "membership",
        billing_period: "monthly",
        base_price_cents: 4_000
      })
      |> json_response(201)
      |> Map.fetch!("package")

    assert copy["id"] != original.id
    assert copy["code"] != original.code
    assert copy["name"] == "Original (αντίγραφο)"
  end
end
