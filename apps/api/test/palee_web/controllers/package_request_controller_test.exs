defmodule PaleeWeb.PackageRequestControllerTest do
  @moduledoc """
  ADR-291 end to end: a box without online payments lists its paid packages;
  a member asks for one («Το θέλω»), it waits 14 days as «Περιμένει πληρωμή»
  granting nothing, shows in the desk's queue with the member, and the
  desk's «Είσπραξη» records the money and assigns the package in one step.
  """
  use PaleeWeb.ConnCase, async: false

  alias Palee.Application.Finance.PackageRequests
  alias Palee.Application.{PublishBoxPublicProfile, UpdateBoxPublicProfile}
  alias Palee.{Finance, Organizations}
  alias Palee.Finance.PackageRequestStore
  alias Palee.Workers.LapsePackageRequestsJob

  import Palee.TestFixtures

  setup do
    admin = admin_fixture(%{nickname: "request_desk"})
    member = user_fixture(%{role: :member, nickname: "request_member"})
    other = user_fixture(%{role: :member, nickname: "request_other"})
    {organization, context} = tenant_fixture(admin, "Desk Request Tenant")
    add_tenant_member(organization, member, :member)
    add_tenant_member(organization, other, :member)

    package = fn name, cents ->
      {:ok, package} =
        Finance.create_package(context, %{
          name: name,
          family: "unlimited",
          billing_period: "monthly",
          base_price_cents: cents
        })

      package
    end

    %{
      admin: admin,
      member: member,
      other: other,
      organization: organization,
      context: context,
      monthly: package.("Μηνιαίο απεριόριστο", 7_000),
      free: package.("Δωρεάν γνωριμία", 0)
    }
  end

  defp member_path(ctx, path), do: "/api/org/#{ctx.organization.slug}/me#{path}"
  defp admin_path(ctx, path), do: "/api/org/#{ctx.organization.slug}/admin#{path}"

  defp ask(conn, ctx, package, user \\ nil) do
    conn
    |> put_bearer_token(user || ctx.member)
    |> post(member_path(ctx, "/packages/#{package.id}/request"), %{})
  end

  defp desk_queue(conn, ctx) do
    conn
    |> put_bearer_token(ctx.admin)
    |> get(admin_path(ctx, "/finance/package-requests"))
    |> json_response(200)
    |> Map.fetch!("requests")
  end

  defp collect(conn, ctx, request_id, method \\ "cash") do
    conn
    |> put_bearer_token(ctx.admin)
    |> post(admin_path(ctx, "/finance/package-requests/#{request_id}/collect"), %{
      payment_method: method
    })
  end

  test "the public package page lists paid packages without online payments",
       %{conn: conn} = ctx do
    {:ok, profile} =
      UpdateBoxPublicProfile.call(ctx.context, %{"about" => "Box", "disciplines" => ["crossfit"]})

    {:ok, _profile} =
      PublishBoxPublicProfile.publish(ctx.context, %{"lock_version" => profile.lock_version})

    page =
      conn
      |> get("/api/public/boxes/#{ctx.organization.slug}/packages")
      |> json_response(200)

    assert page["online_payments"] == false

    # ADR-681: the free package is listed too, asked for like the paid one.
    assert page["packages"] |> Enum.map(&{&1["name"], &1["how"]}) |> Enum.sort() ==
             [{"Δωρεάν γνωριμία", "ask"}, {"Μηνιαίο απεριόριστο", "ask"}]
  end

  test "a member asks for a package and it waits 14 days, granting nothing",
       %{conn: conn} = ctx do
    body = conn |> ask(ctx, ctx.monthly) |> json_response(201)

    assert body["created"] == true
    request = body["request"]
    assert request["status"] == "pending"
    assert request["price_cents"] == 7_000
    assert request["hold_days"] == 14
    assert request["days_left"] == 14
    assert request["hold_until"] == gym_today() |> Date.add(14) |> Date.to_iso8601()

    # Asking again returns the same request.
    again = conn |> ask(ctx, ctx.monthly) |> json_response(200)
    assert again["created"] == false
    assert again["request"]["id"] == request["id"]

    mine =
      conn
      |> put_bearer_token(ctx.member)
      |> get(member_path(ctx, "/package-requests"))
      |> json_response(200)

    assert [%{"id" => id}] = mine["requests"]
    assert id == request["id"]

    # No subscription and nothing owed until the desk takes the money.
    profile = Finance.get_member_profile(ctx.context, ctx.member.id)
    assert profile == nil or (profile[:subscriptions] || []) == []
  end

  test "packages the owner keeps off cannot be asked for, free or paid",
       %{conn: conn} = ctx do
    for package <- [ctx.free, ctx.monthly] do
      {:ok, _off} =
        Finance.update_package(ctx.context, package.id, %{
          sold_online: false,
          sold_online_chosen_at: DateTime.utc_now()
        })

      assert %{"code" => "package_not_for_sale"} =
               conn |> ask(ctx, package) |> json_response(409)
    end
  end

  test "ADR-681: a free package is asked for and «Ενεργοποίηση» starts it with nothing owed",
       %{conn: conn} = ctx do
    request = conn |> ask(ctx, ctx.free) |> json_response(201) |> Map.fetch!("request")
    assert request["price_cents"] == 0
    assert [%{"id" => id}] = desk_queue(conn, ctx)
    assert id == request["id"]

    # There is no money to record.
    refute conn |> collect(ctx, request["id"]) |> Map.fetch!(:status) == 200

    activated =
      conn
      |> put_bearer_token(ctx.admin)
      |> post(admin_path(ctx, "/finance/package-requests/#{request["id"]}/activate-unpaid"), %{})
      |> json_response(200)

    assert activated["request"]["status"] == "activated"
    assert activated["subscription_id"]

    profile = Finance.get_member_profile(ctx.context, ctx.member.id)
    assert [subscription] = profile.package_subscriptions
    assert subscription.status == "active"
    assert subscription.price_cents_snapshot == 0
    # Nothing charged, nothing owed.
    assert profile.invoices == []
    assert desk_queue(conn, ctx) == []
  end

  test "the desk sees who asked and «Είσπραξη» activates the package", %{conn: conn} = ctx do
    request = conn |> ask(ctx, ctx.monthly) |> json_response(201) |> Map.fetch!("request")

    assert [row] = desk_queue(conn, ctx)
    assert row["id"] == request["id"]
    assert row["person"]["user_id"] == ctx.member.id
    assert row["person"]["handle"] == ctx.member.handle

    collected = conn |> collect(ctx, request["id"]) |> json_response(200)

    assert collected["request"]["status"] == "activated"
    assert collected["received"]["amount_cents"] == 7_000
    assert collected["received"]["membership_package_subscription_id"]

    profile = Finance.get_member_profile(ctx.context, ctx.member.id)
    assert profile.membership

    stored =
      Finance.with_tenant_context(ctx.context, fn -> PackageRequestStore.get(request["id"]) end)

    assert stored.membership_payment_id
    assert stored.membership_package_subscription_id
    assert stored.closed_by_id == ctx.admin.id

    # Pressed twice: the money is recorded once.
    assert %{"code" => "package_request_closed"} =
             conn |> collect(ctx, request["id"]) |> json_response(409)

    assert desk_queue(conn, ctx) == []
  end

  test "a package given another way fulfils the waiting request, so it is not collected twice",
       %{conn: conn} = ctx do
    request = conn |> ask(ctx, ctx.monthly) |> json_response(201) |> Map.fetch!("request")

    conn
    |> put_bearer_token(ctx.admin)
    |> post(admin_path(ctx, "/finance/members/#{ctx.member.id}/packages"), %{
      membership_package_id: ctx.monthly.id
    })
    |> json_response(201)

    assert desk_queue(conn, ctx) == []

    stored =
      Finance.with_tenant_context(ctx.context, fn -> PackageRequestStore.get(request["id"]) end)

    assert stored.status == "activated"
    assert stored.membership_package_subscription_id
    assert stored.closed_by_id == ctx.admin.id

    assert %{"code" => "package_request_closed"} =
             conn |> collect(ctx, request["id"]) |> json_response(409)

    # Another person's request for the same package still waits.
    other = conn |> ask(ctx, ctx.monthly, ctx.other) |> json_response(201)
    assert [%{"id" => id}] = desk_queue(conn, ctx)
    assert id == other["request"]["id"]
  end

  test "a desk payment needs a desk payment method", %{conn: conn} = ctx do
    request = conn |> ask(ctx, ctx.monthly) |> json_response(201) |> Map.fetch!("request")
    assert conn |> collect(ctx, request["id"], "online") |> json_response(422)
  end

  test "the member takes a request back; nobody else can", %{conn: conn} = ctx do
    request = conn |> ask(ctx, ctx.monthly) |> json_response(201) |> Map.fetch!("request")
    path = member_path(ctx, "/package-requests/#{request["id"]}/cancel")

    assert conn |> put_bearer_token(ctx.other) |> post(path, %{}) |> json_response(404)

    cancelled = conn |> put_bearer_token(ctx.member) |> post(path, %{}) |> json_response(200)
    assert cancelled["request"]["status"] == "cancelled"
    assert desk_queue(conn, ctx) == []

    assert %{"code" => "package_request_closed"} =
             conn |> put_bearer_token(ctx.member) |> post(path, %{}) |> json_response(409)
  end

  test "after 14 days a request leaves the queue and is closed as lapsed",
       %{conn: conn} = ctx do
    {:ok, old, :created} =
      PackageRequestStore.with_tenant_context(ctx.context, fn ->
        PackageRequestStore.request(%{
          user_id: ctx.member.id,
          membership_package_id: ctx.monthly.id,
          package_name_snapshot: ctx.monthly.name,
          price_cents_snapshot: 7_000,
          currency: "EUR",
          source: "member",
          requested_by_id: ctx.member.id,
          hold_until: Date.add(gym_today(), -1),
          today: Date.add(gym_today(), -15)
        })
      end)

    assert desk_queue(conn, ctx) == []
    assert PackageRequests.mine(Map.put(ctx.context, :user_id, ctx.member.id)) == []

    assert %{"code" => "package_request_closed"} =
             conn |> collect(ctx, old.id) |> json_response(409)

    assert LapsePackageRequestsJob.run(%{organization_id: ctx.organization.id}) == 1

    lapsed =
      PackageRequestStore.with_tenant_context(ctx.context, fn ->
        PackageRequestStore.get(old.id)
      end)

    assert lapsed.status == "lapsed"

    # A new request can be made for the same package.
    assert conn |> ask(ctx, ctx.monthly) |> json_response(201)
  end

  test "the desk sees that someone already got another package, and declines saying so",
       %{conn: conn} = ctx do
    request = conn |> ask(ctx, ctx.monthly) |> json_response(201) |> Map.fetch!("request")
    assert [%{"holds_package" => nil}] = desk_queue(conn, ctx)

    {:ok, membership} =
      Finance.upsert_membership(ctx.context, ctx.member.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "direct"
      })

    {:ok, given} =
      Finance.create_package(ctx.context, %{
        name: "10 επισκέψεις",
        family: "unlimited",
        billing_period: "one_off",
        base_price_cents: 4_000
      })

    {:ok, subscription} = Finance.assign_package(ctx.context, membership.id, given.id, %{})

    assert [%{"id" => id, "holds_package" => holds}] = desk_queue(conn, ctx)
    assert id == request["id"]
    assert holds == %{"subscription_id" => subscription.id, "package_name" => "10 επισκέψεις"}

    conn
    |> put_bearer_token(ctx.admin)
    |> post(admin_path(ctx, "/finance/package-requests/#{id}/decline"), %{
      reason: "Σου δώσαμε το «10 επισκέψεις» αντί για το «Μηνιαίο απεριόριστο»."
    })
    |> json_response(200)

    assert desk_queue(conn, ctx) == []
  end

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
end
