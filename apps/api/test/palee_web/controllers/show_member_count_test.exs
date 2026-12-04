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

    # Off: no number, and (ADR-1010) only the people the member follows.
    assert %{"count" => nil, "scope" => "followed", "members" => []} = club_members.()

    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
    |> json_response(200)

    assert %{"count" => count, "scope" => "all"} = club_members.()
    assert is_integer(count) and count >= 1
  end

  test "ADR-1010: while the count is hidden the club «Μέλη» lists only who you follow; staff see all",
       ctx do
    %{organization: organization, owner: owner} =
      business("Λίστα Κάουντ #{System.unique_integer([:positive])}")

    reader = user_fixture()
    friend = user_fixture()
    stranger = user_fixture()
    coach = user_fixture()
    for person <- [reader, friend, stranger], do: join(organization, person, :member)
    join(organization, coach, :coach)

    club_id =
      ctx.as.(reader)
      |> get("/api/me/clubs")
      |> json_response(200)
      |> Map.fetch!("clubs")
      |> Enum.find(&(&1["kind"] == "gym" and &1["organization_id"] == organization.id))
      |> Map.fetch!("id")

    listed = fn person, query ->
      body =
        ctx.as.(person)
        |> get("/api/me/clubs/#{club_id}/members#{query}")
        |> json_response(200)

      {body["scope"], body["count"], body["members"] |> Enum.map(& &1["id"]) |> MapSet.new()}
    end

    # Following nobody: an empty list that says why, never the size.
    assert {"followed", nil, none} = listed.(reader, "")
    assert MapSet.size(none) == 0

    ctx.as.(reader)
    |> post("/api/me/follows", %{target_type: "user", target_id: friend.id})
    |> json_response(200)

    assert {"followed", nil, only_friend} = listed.(reader, "")
    assert only_friend == MapSet.new([friend.id])

    # Search stays inside the people you follow.
    stranger_name = URI.encode_www_form(stranger.nickname || "zzz-none")
    assert {"followed", nil, found} = listed.(reader, "?q=#{stranger_name}")
    refute MapSet.member?(found, stranger.id)

    # Staff of the business see everyone: they see the size on their screens anyway.
    for person <- [owner, coach] do
      assert {"all", nil, everyone} = listed.(person, "")
      assert MapSet.subset?(MapSet.new([reader.id, friend.id, stranger.id]), everyone)
    end

    # Shown: everyone sees the whole list again.
    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
    |> json_response(200)

    assert {"all", count, everyone} = listed.(reader, "")
    assert count == MapSet.size(everyone)
    assert MapSet.subset?(MapSet.new([friend.id, stranger.id]), everyone)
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

  test "ADR-1011: in-box people search gives no count away and keeps opted-out people out",
       ctx do
    %{organization: organization, owner: owner} =
      business("Αναζήτηση Κάουντ #{System.unique_integer([:positive])}")

    tag = "srch#{System.unique_integer([:positive])}"
    reader = user_fixture()
    join(organization, reader, :member)

    people =
      for n <- 1..10 do
        person = user_fixture(%{nickname: "#{tag}_p#{n}"})
        join(organization, person, :member)
        person
      end

    [friend, opted_out | _] = people

    ctx.as.(reader)
    |> post("/api/me/follows", %{target_type: "user", target_id: friend.id})
    |> json_response(200)

    ctx.as.(opted_out)
    |> put_req_header("content-type", "application/json")
    |> put("/api/me/social/member-visibility", Jason.encode!(%{hidden: true}))
    |> json_response(200)

    found = fn person, q ->
      ctx.as.(person)
      |> put_req_header("x-organization-slug", organization.slug)
      |> get("/api/me/search/users?q=#{URI.encode_www_form(q)}")
      |> json_response(200)
      |> Map.fetch!("users")
    end

    ids = fn users -> users |> Enum.map(& &1["id"]) |> MapSet.new() end

    # Hidden count (the default): nothing typed → only people you follow.
    assert ids.(found.(reader, "")) == MapSet.new([friend.id])
    # Fewer than 3 characters → nothing.
    assert found.(reader, "sr") == []
    # A real query: at most 8, never the opted-out person, never a role.
    results = found.(reader, tag)
    assert length(results) == 8
    refute MapSet.member?(ids.(results), opted_out.id)
    assert Enum.all?(results, &is_nil(&1["role"]))

    # Staff search as before: everyone, roles included.
    staff_results = found.(owner, tag)
    assert MapSet.subset?(MapSet.new(Enum.map(people, & &1.id)), ids.(staff_results))
    assert Enum.all?(staff_results, &is_binary(&1["role"]))

    # Count shown: no length or size limit beyond the usual 20, opt-out still holds.
    ctx.as.(owner)
    |> patch(settings_path(organization), %{public_page: %{show_member_count: true}})
    |> json_response(200)

    shown = found.(reader, tag)
    assert length(shown) == 9
    refute MapSet.member?(ids.(shown), opted_out.id)
    assert Enum.all?(shown, &is_nil(&1["role"]))
    assert length(found.(reader, "")) > 1
  end

  test "ADR-1011: the followers count has its own switch that follows the member count until set",
       ctx do
    %{organization: organization, owner: owner} =
      business("Ακόλουθοι Κάουντ #{System.unique_integer([:positive])}")

    fan = user_fixture()

    ctx.as.(fan)
    |> post("/api/me/follows", %{target_type: "organization", target_id: organization.id})
    |> json_response(200)

    settings = fn ->
      ctx.as.(owner)
      |> get(settings_path(organization))
      |> json_response(200)
      |> Map.fetch!("public_page")
    end

    set = fn changes ->
      ctx.as.(owner)
      |> patch(settings_path(organization), %{public_page: changes})
      |> json_response(200)
      |> Map.fetch!("public_page")
    end

    followers = fn -> public_page(organization)["followers_count"] end

    # Discreet by default: neither number is public.
    assert %{"show_member_count" => false, "show_follower_count" => false} = settings.()
    assert followers.() == nil

    # Unset, it follows the member count.
    assert %{"show_member_count" => true, "show_follower_count" => true} =
             set.(%{show_member_count: true})

    assert followers.() == 1

    # Its own choice wins either way.
    assert %{"show_member_count" => true, "show_follower_count" => false} =
             set.(%{show_follower_count: false})

    assert followers.() == nil

    assert %{"show_member_count" => false, "show_follower_count" => true} =
             set.(%{show_member_count: false, show_follower_count: true})

    assert followers.() == 1
    assert %{"member_count" => nil} = public_page(organization)

    assert ctx.as.(owner)
           |> patch(settings_path(organization), %{public_page: %{show_follower_count: "maybe"}})
           |> json_response(422)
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
