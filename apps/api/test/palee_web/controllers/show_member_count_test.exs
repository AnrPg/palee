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

  test "an open club's size hides with the box's member count, except for its staff", ctx do
    %{organization: organization, owner: owner} =
      business("Open Κάουντ #{System.unique_integer([:positive])}")

    member = user_fixture()
    join(organization, member, :member)
    outsider = user_fixture()

    staff_clubs = "/api/org/#{organization.slug}/admin/community/clubs"

    %{"club" => %{"id" => club_id}} =
      ctx.as.(owner)
      |> post(staff_clubs, %{name: "Κάουντ runners", join_policy: "open"})
      |> json_response(201)

    %{"club" => %{"id" => empty_id}} =
      ctx.as.(owner)
      |> post(staff_clubs, %{name: "Κάουντ empty", join_policy: "open"})
      |> json_response(201)

    for person <- [member, outsider] do
      ctx.as.(person) |> post("/api/me/open-clubs/#{club_id}/membership") |> json_response(200)
    end

    sizes = fn ->
      shown = fn person ->
        ctx.as.(person) |> get("/api/me/open-clubs/#{club_id}") |> json_response(200)
      end

      %{
        member: shown.(member)["club"]["member_count"],
        outsider: shown.(outsider)["club"]["member_count"],
        discover:
          ctx.as.(member)
          |> get("/api/me/community/discover?q=runners")
          |> json_response(200)
          |> Map.fetch!("clubs")
          |> Enum.map(& &1["member_count"]),
        public_page:
          organization
          |> public_page()
          |> Map.fetch!("open_clubs")
          |> Map.new(&{&1["id"], &1["member_count"]}),
        tab:
          ctx.as.(outsider)
          |> get("/api/me/clubs/#{club_id}/members")
          |> json_response(200)
          |> Map.fetch!("count"),
        staff:
          ctx.as.(owner)
          |> get(staff_clubs)
          |> json_response(200)
          |> Map.fetch!("clubs")
          |> Map.new(&{&1["id"], &1["member_count"]})
      }
    end

    # Off (the default): no member-facing answer carries a size; staff keep theirs.
    assert %{
             member: nil,
             outsider: nil,
             discover: [nil],
             public_page: %{^club_id => nil, ^empty_id => nil},
             tab: nil,
             staff: %{^club_id => 2, ^empty_id => 0}
           } = sizes.()

    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
    |> json_response(200)

    # On: everyone sees it, and an empty club says 0 rather than nothing.
    assert %{
             member: 2,
             outsider: 2,
             discover: [2],
             public_page: %{^club_id => 2, ^empty_id => 0},
             tab: 1,
             staff: %{^club_id => 2, ^empty_id => 0}
           } = sizes.()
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
