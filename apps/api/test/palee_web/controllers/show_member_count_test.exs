defmodule PaleeWeb.ShowMemberCountTest do
  @moduledoc """
  ADR-890: a business chooses whether visitors see how many clients it has.
  Off by default; when off no public answer carries a count (page, «Βρες»
  cards); when on a box shows its box members and an independent coach
  every client. Staff, guests and people who left never count.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.Application.{PublishBoxPublicProfile, UpdateBoxPublicProfile}
  alias Palee.Organizations

  setup %{conn: conn} do
    %{as: fn user -> conn |> recycle() |> put_bearer_token(user) end}
  end

  defp business(name, kind \\ "gym") do
    {:ok, organization} = Organizations.create_organization(%{name: name})
    owner = user_fixture()
    join(organization, owner, :owner)

    {:ok, context} = Organizations.resolve_tenant_context(owner, organization.slug)
    if kind == "coach", do: :ok = Organizations.put_provider_kind(context, "coach")

    {:ok, profile} =
      UpdateBoxPublicProfile.call(context, %{
        "about" => "Καλώς ήρθες.",
        "disciplines" => ["crossfit"]
      })

    {:ok, _profile} =
      PublishBoxPublicProfile.publish(context, %{"lock_version" => profile.lock_version})

    %{organization: organization, owner: owner}
  end

  defp join(organization, user, role, status \\ :active) do
    {:ok, membership} =
      Organizations.add_membership(%{
        organization_id: organization.id,
        user_id: user.id,
        role: role,
        status: status,
        joined_at: DateTime.utc_now()
      })

    membership
  end

  defp settings_path(organization), do: "/api/org/#{organization.slug}/admin/settings"

  defp public_page(organization),
    do: build_conn() |> get("/api/public/boxes/#{organization.slug}") |> json_response(200)

  defp search(ctx, user, q) do
    ctx.as.(user)
    |> get("/api/box-search?q=#{URI.encode_www_form(q)}")
    |> json_response(200)
    |> Map.fetch!("boxes")
  end

  test "off by default: no public answer carries the count", ctx do
    name = "Κάουντ Box #{System.unique_integer([:positive])}"
    %{organization: organization, owner: owner} = business(name)
    join(organization, user_fixture(), :member)

    assert %{"show_member_count" => false} =
             ctx.as.(owner)
             |> get(settings_path(organization))
             |> json_response(200)
             |> Map.fetch!("public_page")

    assert %{"member_count" => nil} = public_page(organization)
    assert [%{"member_count" => nil}] = search(ctx, user_fixture(), name)
  end

  test "on: a box shows its box members, never staff, guests or people who left", ctx do
    name = "Μέτρημα Box #{System.unique_integer([:positive])}"
    %{organization: organization, owner: owner} = business(name)

    for _ <- 1..3, do: join(organization, user_fixture(), :member)
    join(organization, user_fixture(), :coach)
    join(organization, user_fixture(), :guest)
    join(organization, user_fixture(), :athlete)
    join(organization, user_fixture(), :member, :suspended)

    assert %{"public_page" => %{"show_member_count" => true}} =
             ctx.as.(owner)
             |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
             |> json_response(200)

    assert %{"member_count" => 3, "box" => %{"provider_kind" => "gym"}} =
             public_page(organization)

    assert [%{"member_count" => 3}] = search(ctx, user_fixture(), name)

    # Turned off again, the count is gone everywhere.
    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: false}})
    |> json_response(200)

    assert %{"member_count" => nil} = public_page(organization)
    assert [%{"member_count" => nil}] = search(ctx, user_fixture(), name)
  end

  test "on: an independent coach shows every client, box members and online athletes", ctx do
    %{organization: organization, owner: owner} =
      business("Coach Κάουντ #{System.unique_integer([:positive])}", "coach")

    join(organization, user_fixture(), :member)
    join(organization, user_fixture(), :athlete)

    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
    |> json_response(200)

    assert %{"member_count" => 2, "box" => %{"provider_kind" => "coach"}} =
             public_page(organization)
  end

  test "inside the app too: the box club's «Μέλη» count follows the setting", ctx do
    %{organization: organization, owner: owner} =
      business("Club Κάουντ #{System.unique_integer([:positive])}")

    member = user_fixture()
    join(organization, member, :member)
    join(organization, user_fixture(), :member)

    club_members = fn ->
      club =
        ctx.as.(member)
        |> get("/api/me/clubs")
        |> json_response(200)
        |> Map.fetch!("clubs")
        |> Enum.find(&(&1["kind"] == "gym" and &1["organization_id"] == organization.id))

      ctx.as.(member) |> get("/api/me/clubs/#{club["id"]}/members") |> json_response(200)
    end

    # Off: the list is there, the number is not.
    assert %{"count" => nil, "members" => [_ | _]} = club_members.()

    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
    |> json_response(200)

    assert %{"count" => count} = club_members.()
    assert is_integer(count) and count >= 1
  end

  test "only staff who manage settings change it", ctx do
    %{organization: organization} = business("Άδεια Box #{System.unique_integer([:positive])}")
    member = user_fixture()
    join(organization, member, :member)

    assert ctx.as.(member)
           |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
           |> json_response(403)

    assert ctx.as.(member) |> get(settings_path(organization)) |> json_response(403)
    assert %{"member_count" => nil} = public_page(organization)
  end

  test "a value that is not true or false is refused", ctx do
    %{organization: organization, owner: owner} =
      business("Λάθος Box #{System.unique_integer([:positive])}")

    assert ctx.as.(owner)
           |> patch(settings_path(organization), %{public_page: %{show_member_count: "maybe"}})
           |> json_response(422)
  end
end
