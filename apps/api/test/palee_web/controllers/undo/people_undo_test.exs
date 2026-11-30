defmodule PaleeWeb.Undo.PeopleUndoTest do
  @moduledoc """
  ADR-860, people: roles, head coach, branches, home branch, role access,
  «Το είδα», contacts, the people settings pages, a lead's details and an
  open club come back with «Αναίρεση» and go again with «Επανάληψη»,
  through the same rules as the screens; a change by someone else in
  between refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Channels, Documents, Facility, Organizations, Repo, Retention}

  setup %{conn: conn} do
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    person = fn role ->
      user = if role == :owner, do: admin_fixture(), else: user_fixture()
      {:ok, _} = Organizations.ensure_legacy_membership_for_migration(user, role)
      user
    end

    owner_user = person.(:owner)
    other_user = person.(:admin)
    slug = Organizations.legacy_organization_slug()
    {:ok, context} = Organizations.resolve_tenant_context(owner_user, slug)

    %{
      organization: organization,
      person: person,
      owner_user: owner_user,
      owner: put_bearer_token(conn, owner_user),
      other_user: other_user,
      other: put_bearer_token(conn, other_user),
      context: context,
      admin: "/api/org/#{slug}/admin",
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

  defp undo(ctx, conn \\ nil), do: send_json(conn || ctx.owner, :post, "#{ctx.staff}/undo")
  defp redo(ctx, conn \\ nil), do: send_json(conn || ctx.owner, :post, "#{ctx.staff}/redo")

  defp roles(ctx, user),
    do: ctx.organization.id |> Organizations.member_roles(user.id) |> Enum.map(&to_string/1)

  defp summary(ctx, user), do: Organizations.membership_summary(ctx.organization.id, user.id)

  # A plan with exactly one more staff seat than the box uses now.
  defp plan_with_seats(ctx, seats) do
    vendor = user_fixture()
    {:ok, _vendor} = Organizations.grant_vendor(vendor.id)
    vendor = put_bearer_token(build_conn(), vendor)
    code = "tight#{System.unique_integer([:positive])}"

    vendor
    |> send_json(:post, "/api/platform/plans", %{
      code: code,
      audience: "coach",
      name: "Tight",
      limits: %{staff_seats: seats},
      monthly_price_cents: 0
    })
    |> json_response(201)

    vendor
    |> send_json(:put, "/api/platform/organizations/#{ctx.organization.id}/plan", %{
      plan_code: code,
      status: "comped",
      price_override_cents: 0
    })
    |> json_response(200)
  end

  describe "roles" do
    test "a role change comes back, and goes again", ctx do
      coach = ctx.person.(:coach)

      conn = send_json(ctx.owner, :patch, "#{ctx.admin}/users/#{coach.id}/role", %{role: "admin"})
      assert json_response(conn, 200)
      assert %{"action" => "member.role_change", "kind" => "reversible"} = offered(conn)
      assert roles(ctx, coach) == ["admin"]

      assert %{"done" => %{"action" => "member.role_change"}} =
               ctx |> undo() |> json_response(200)

      assert roles(ctx, coach) == ["coach"]

      ctx |> redo() |> json_response(200)
      assert roles(ctx, coach) == ["admin"]
    end

    test "someone else's change in between refuses the undo", ctx do
      desk = ctx.person.(:front_desk)

      ctx.owner
      |> send_json(:put, "#{ctx.admin}/users/#{desk.id}/roles", %{roles: ["coach"]})
      |> json_response(200)

      ctx.other
      |> send_json(:put, "#{ctx.admin}/users/#{desk.id}/roles", %{roles: ["janitor"]})
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
      assert roles(ctx, desk) == ["janitor"]
    end

    test "the undo keeps the rules: someone who may no longer grant roles cannot", ctx do
      desk = ctx.person.(:front_desk)

      ctx.other
      |> send_json(:put, "#{ctx.admin}/users/#{desk.id}/roles", %{roles: ["coach"]})
      |> json_response(200)

      # The admin is now a coach: undoing their own role change is refused.
      ctx.owner
      |> send_json(:put, "#{ctx.admin}/users/#{ctx.other_user.id}/roles", %{roles: ["coach"]})
      |> json_response(200)

      conn = undo(ctx, ctx.other)
      assert conn.status in [403, 409, 422]
      assert roles(ctx, desk) == ["coach"]
    end

    test "leaving a client role offers nothing (bookings and programmes would not come back)",
         ctx do
      member = ctx.person.(:member)

      conn =
        send_json(ctx.owner, :put, "#{ctx.admin}/users/#{member.id}/roles", %{roles: ["coach"]})

      assert json_response(conn, 200)
      assert get_resp_header(conn, "x-palee-undo") == []
    end

    test "a ledger change of several people is one undo", ctx do
      one = ctx.person.(:member)
      two = ctx.person.(:member)

      conn =
        send_json(ctx.owner, :post, "#{ctx.admin}/users/roles/changes", %{
          user_ids: [one.id, two.id],
          add: ["guest"]
        })

      assert json_response(conn, 200)
      assert %{"action" => "member.role_change"} = offered(conn)
      assert roles(ctx, one) == ["member", "guest"]

      ctx |> undo() |> json_response(200)
      assert roles(ctx, one) == ["member"]
      assert roles(ctx, two) == ["member"]

      ctx |> redo() |> json_response(200)
      assert roles(ctx, two) == ["member", "guest"]
    end
  end

  describe "a change of several people is taken back all or nothing" do
    test "one person who cannot take the role again: nobody changes, and the answer names them",
         ctx do
      one = ctx.person.(:member)
      two = ctx.person.(:member)

      conn =
        send_json(ctx.owner, :post, "#{ctx.admin}/users/roles/changes", %{
          user_ids: [one.id, two.id],
          add: ["coach"]
        })

      assert %{"results" => [%{"status" => "changed"}, %{"status" => "changed"}]} =
               json_response(conn, 200)

      ctx |> undo() |> json_response(200)
      assert roles(ctx, one) == ["member"] and roles(ctx, two) == ["member"]

      # Room for one more staff member only: the redo would seat the first
      # and be refused for the second.
      {:ok, %{"staff_seats" => used}} = Organizations.seat_usage(ctx.context)
      plan_with_seats(ctx, used + 1)

      assert %{"code" => "undo_conflict", "details" => details} =
               ctx |> redo() |> json_response(409)

      assert details["person_user_id"] == two.id
      assert details["person_name"]
      assert details["reason"] == "plan_limit_reached"
      assert roles(ctx, one) == ["member"]
      assert roles(ctx, two) == ["member"]
    end

    test "someone changed since: nobody is reverted, and the answer names them", ctx do
      one = ctx.person.(:member)
      two = ctx.person.(:member)

      send_json(ctx.owner, :post, "#{ctx.admin}/users/roles/changes", %{
        user_ids: [one.id, two.id],
        add: ["coach"]
      })
      |> json_response(200)

      ctx.other
      |> send_json(:put, "#{ctx.admin}/users/#{two.id}/roles", %{roles: ["member", "janitor"]})
      |> json_response(200)

      assert %{"code" => "undo_conflict", "details" => %{"person_user_id" => person}} =
               ctx |> undo() |> json_response(409)

      assert person == two.id
      assert roles(ctx, one) == ["coach", "member"]
    end

    test "a change of the role the person buys as offers nothing", ctx do
      coach = ctx.person.(:coach)

      conn =
        send_json(ctx.owner, :put, "#{ctx.admin}/users/#{coach.id}/roles", %{
          roles: ["coach", "guest"]
        })

      assert json_response(conn, 200)
      assert get_resp_header(conn, "x-palee-undo") == []
    end
  end

  test "head coach comes back and goes again", ctx do
    coach = ctx.person.(:coach)
    path = "#{ctx.admin}/users/#{coach.id}/coach-scope"

    conn = send_json(ctx.owner, :patch, path, %{coach_scope: "all"})
    assert %{"action" => "member.coach_scope_change"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert summary(ctx, coach).coach_scope == "own"

    ctx |> redo() |> json_response(200)
    assert summary(ctx, coach).coach_scope == "all"

    # Someone else sets it back meanwhile: nothing to undo any more.
    ctx.other |> send_json(:patch, path, %{coach_scope: "own"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end

  test "staff branches and home branch come back and go again", ctx do
    {:ok, kifisia} = Facility.create_location(ctx.context, %{name: "Kifisia"})
    desk = ctx.person.(:front_desk)

    conn =
      send_json(ctx.owner, :put, "#{ctx.admin}/users/#{desk.id}/location-scope", %{
        all_locations: false,
        location_ids: [kifisia.id]
      })

    assert %{"action" => "member.branches_change"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert Organizations.stored_location_scope(ctx.context, desk.id) == :all

    ctx |> redo() |> json_response(200)
    assert Organizations.stored_location_scope(ctx.context, desk.id) == [kifisia.id]

    member = ctx.person.(:member)
    path = "#{ctx.admin}/users/#{member.id}/home-location"

    conn = send_json(ctx.owner, :put, path, %{location_id: kifisia.id})
    assert %{"action" => "member.home_branch_change"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert summary(ctx, member).home_location_id == nil

    ctx |> redo() |> json_response(200)
    assert summary(ctx, member).home_location_id == kifisia.id

    ctx.other |> send_json(:put, path, %{location_id: nil}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end

  test "what a role unlocks comes back and goes again", ctx do
    path = "#{ctx.admin}/role-access/front_desk"
    grants = fn -> ctx.context |> Organizations.get_role_grants() |> elem(1) end

    conn = send_json(ctx.owner, :put, path, %{capabilities: ["manage_billing"]})
    assert %{"action" => "role_access.change", "label" => "front_desk"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert Map.get(grants.(), "front_desk", []) == []

    ctx |> redo() |> json_response(200)
    assert grants.()["front_desk"] == ["manage_billing"]

    ctx.other |> send_json(:put, path, %{capabilities: []}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end

  test "«Το είδα» comes back and goes again", ctx do
    member = ctx.person.(:member)
    now = DateTime.utc_now()

    {:ok, _risk} =
      Retention.put(ctx.context, member.id, %{
        score: 80,
        level: "high",
        computed_at: now,
        level_since: now
      })

    path = "#{ctx.admin}/members-at-risk/#{member.id}/snooze"
    conn = send_json(ctx.owner, :post, path, %{days: 7})
    assert %{"action" => "member.risk_snooze"} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert Retention.get(ctx.context, member.id).snoozed_until == nil

    ctx |> redo() |> json_response(200)
    assert %Date{} = Retention.get(ctx.context, member.id).snoozed_until

    ctx.other |> send_json(:post, path, %{days: 0}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end

  test "a contact saved by staff goes, or gets its number back", ctx do
    member = ctx.person.(:member)
    path = "#{ctx.admin}/channels/contacts"
    contact = fn -> Channels.find_contact(ctx.context, {:user, member.id}) end

    conn = send_json(ctx.owner, :put, path, %{user_id: member.id, phone: "6941112233"})
    assert %{"action" => "contact.save"} = offered(conn)

    # It was new: the undo takes it away, the redo brings it back.
    ctx |> undo() |> json_response(200)
    assert contact.() == nil

    ctx |> redo() |> json_response(200)
    assert %{phone_e164: "+306941112233"} = contact.()

    send_json(ctx.owner, :put, path, %{user_id: member.id, phone: "6949998877"})
    |> json_response(200)

    ctx |> undo() |> json_response(200)
    assert %{phone_e164: "+306941112233"} = contact.()

    # A consent given after the number changed was given for that number: the
    # old number never comes back with it.
    %{"contact" => %{"id" => contact_id}} =
      send_json(ctx.owner, :put, path, %{user_id: member.id, phone: "6945554433"})
      |> json_response(200)

    send_json(ctx.owner, :put, "#{path}/#{contact_id}/consents", %{
      channel: "sms",
      purpose: "service",
      granted: true
    })
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
    assert %{phone_e164: "+306945554433"} = contact.()

    send_json(ctx.owner, :put, path, %{user_id: member.id, locale: "en"}) |> json_response(200)
    ctx.other |> send_json(:put, path, %{user_id: member.id, locale: "de"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end

  describe "a contact the save created" do
    defp sent_message(ctx, contact_id) do
      %Palee.Channels.Message{organization_id: ctx.organization.id}
      |> Palee.Channels.Message.changeset(%{
        contact_id: contact_id,
        channel: "sms",
        purpose: "service",
        template_key: "custom",
        locale: "el",
        body: "Hello",
        to_phone: "+306941112233",
        idempotency_key: "undo-test-#{System.unique_integer([:positive])}",
        status: "sent",
        provider: "sandbox",
        account_mode: "palee",
        source: "staff",
        cost_cents: 7
      })
      |> Repo.insert!()
    end

    defp contact_rows(id),
      do:
        Repo.query!("SELECT count(*) FROM channel_contacts WHERE id = $1", [
          Ecto.UUID.dump!(id)
        ]).rows

    test "with messages: the number leaves the person, the history and its costs stay", ctx do
      member = ctx.person.(:member)
      path = "#{ctx.admin}/channels/contacts"

      %{"contact" => %{"id" => contact_id}} =
        send_json(ctx.owner, :put, path, %{user_id: member.id, phone: "6941112233"})
        |> json_response(200)

      message = sent_message(ctx, contact_id)

      ctx |> undo() |> json_response(200)

      # Gone from the person and from sending (delivery reads it by id) ...
      assert Channels.find_contact(ctx.context, {:user, member.id}) == nil
      assert Palee.Channels.Contacts.get(ctx.context, contact_id) == nil

      assert %{"contacts" => []} =
               ctx.owner
               |> recycle()
               |> get("#{path}?user_ids=#{member.id}")
               |> json_response(200)

      # ... while the history stays.
      assert contact_rows(contact_id) == [[1]]
      assert %{cost_cents: 7} = Repo.get!(Palee.Channels.Message, message.id)

      # The redo brings the same contact back.
      ctx |> redo() |> json_response(200)

      assert %{id: ^contact_id, phone_e164: "+306941112233"} =
               Channels.find_contact(ctx.context, {:user, member.id})
    end

    test "a STOP reply to the removed number does not bring it back", ctx do
      member = ctx.person.(:member)

      %{"contact" => %{"id" => contact_id}} =
        ctx.owner
        |> send_json(:put, "#{ctx.admin}/channels/contacts", %{
          user_id: member.id,
          phone: "6941112233"
        })
        |> json_response(200)

      _message = sent_message(ctx, contact_id)
      ctx |> undo() |> json_response(200)

      {:ok, _stopped} =
        Palee.Channels.Contacts.stop(ctx.context, "+306941112233", DateTime.utc_now())

      assert Channels.find_contact(ctx.context, {:user, member.id}) == nil
      assert contact_rows(contact_id) == [[1]]
    end

    test "without messages: deleted", ctx do
      member = ctx.person.(:member)

      %{"contact" => %{"id" => contact_id}} =
        ctx.owner
        |> send_json(:put, "#{ctx.admin}/channels/contacts", %{
          user_id: member.id,
          phone: "6941112233"
        })
        |> json_response(200)

      ctx |> undo() |> json_response(200)
      assert contact_rows(contact_id) == [[0]]
    end
  end

  describe "settings pages" do
    test "community: who may start groups comes back", ctx do
      path = "#{ctx.admin}/community/settings"

      conn = send_json(ctx.owner, :put, path, %{member_groups: "none"})
      assert %{"action" => "community.settings_update"} = offered(conn)

      ctx |> undo() |> json_response(200)
      assert Palee.Community.community_settings(ctx.context).member_groups == "approval"

      ctx |> redo() |> json_response(200)
      assert Palee.Community.community_settings(ctx.context).member_groups == "none"

      ctx.other |> send_json(:put, path, %{member_groups: "free"}) |> json_response(200)
      assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
    end

    test "documents: the fields a save changed come back", ctx do
      path = "#{ctx.admin}/documents/settings"

      conn =
        send_json(ctx.owner, :put, path, %{
          health_certificate_required: true,
          health_certificate_validity_months: 6
        })

      assert %{"action" => "document.settings_update"} = offered(conn)

      ctx |> undo() |> json_response(200)

      assert %{health_certificate_required: false, health_certificate_validity_months: 12} =
               Documents.settings(ctx.context)

      ctx |> redo() |> json_response(200)
      assert %{health_certificate_validity_months: 6} = Documents.settings(ctx.context)

      ctx.other
      |> send_json(:put, path, %{health_certificate_validity_months: 3})
      |> json_response(200)

      assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
    end

    test "review asks: switched on, back off", ctx do
      path = "#{ctx.admin}/review-asks/settings"

      conn = send_json(ctx.owner, :put, path, %{lock_version: 0, enabled: true})
      assert %{"action" => "review_asks.update"} = offered(conn)

      ctx |> undo() |> json_response(200)
      refute Palee.ReviewAsks.settings(ctx.context).enabled

      ctx |> redo() |> json_response(200)
      assert Palee.ReviewAsks.settings(ctx.context).enabled
    end
  end

  test "a lead's details and owner come back and go again", ctx do
    %{"lead" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/leads", %{
        name: "Maria",
        phone: "6941112233",
        source: "walk_in"
      })
      |> json_response(201)

    path = "#{ctx.admin}/leads/#{id}"

    conn =
      send_json(ctx.owner, :patch, path, %{name: "Maria P.", owner_id: ctx.other_user.id})

    assert %{"action" => "lead.update", "label" => "Maria P."} = offered(conn)

    ctx |> undo() |> json_response(200)
    assert %{name: "Maria", owner_id: nil} = Palee.Leads.get(ctx.context, id)

    ctx |> redo() |> json_response(200)
    assert %{name: "Maria P."} = Palee.Leads.get(ctx.context, id)

    ctx.other |> send_json(:patch, path, %{name: "Mary"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end

  defmodule FailingUndoStore do
    @moduledoc false
    def forget(_organization_id, _match), do: raise("undo store down")
  end

  test "a lead's erasure and its forgetting go together", ctx do
    %{"lead" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/leads", %{name: "Eleni", phone: "6941112200"})
      |> json_response(201)

    store = Application.fetch_env!(:palee, :undo_store)
    Application.put_env(:palee, :undo_store, FailingUndoStore)

    try do
      assert_raise RuntimeError, fn ->
        Palee.Application.Leads.StaffLeads.erase(ctx.context, id)
      end
    after
      Application.put_env(:palee, :undo_store, store)
    end

    # Forgetting failed: the lead is still there, nothing half done.
    assert %{name: "Eleni"} = Palee.Leads.get(ctx.context, id)
  end

  test "erasing a lead forgets every undo that kept its details", ctx do
    %{"lead" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/leads", %{name: "Nikos", phone: "6941110000"})
      |> json_response(201)

    path = "#{ctx.admin}/leads/#{id}"
    ctx.owner |> send_json(:patch, path, %{email: "nikos@example.com"}) |> json_response(200)
    ctx.other |> send_json(:patch, path, %{name: "Nikos K."}) |> json_response(200)

    assert response(send_json(ctx.owner, :delete, path), 204)

    assert %{"code" => "nothing_to_undo"} = ctx |> undo() |> json_response(422)
    assert %{"code" => "nothing_to_undo"} = ctx |> undo(ctx.other) |> json_response(422)

    assert %{rows: [[0]]} =
             Repo.query!(
               "SELECT count(*) FROM undo_entries WHERE subject @> $1",
               [%{"lead_id" => id}]
             )
  end

  test "an open club's details come back and go again", ctx do
    %{"club" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/community/clubs", %{
        name: "Trail runs",
        join_policy: "approval"
      })
      |> json_response(201)

    path = "#{ctx.admin}/community/clubs/#{id}"

    conn = send_json(ctx.owner, :patch, path, %{name: "Saturday trail", join_policy: "open"})
    assert %{"action" => "club.update", "label" => "Saturday trail"} = offered(conn)

    club = fn ->
      ctx.owner |> recycle() |> get(path) |> json_response(200) |> Map.fetch!("club")
    end

    ctx |> undo() |> json_response(200)
    assert %{"name" => "Trail runs", "join_policy" => "approval"} = club.()

    ctx |> redo() |> json_response(200)
    assert %{"name" => "Saturday trail", "join_policy" => "open"} = club.()

    ctx.other |> send_json(:patch, path, %{name: "Sunday trail"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = ctx |> undo() |> json_response(409)
  end
end
