defmodule PaleeWeb.GroupWodVariationsControllerTest do
  @moduledoc """
  ADR-201: one workout programmed for several people at once. Each person is
  programmed exactly as the one-person endpoint would program them alone; the
  answer lists one result per person and a failure never undoes the others.
  """
  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Finance, Organizations, Scheduling}
  alias Palee.Application.ProgramWorkoutForUsers

  @programming_plan %{
    "entitlement_version" => 1,
    "channels" => ["in_person", "personal_programming"],
    "capabilities" => [
      "book_classes",
      "execute_class_workouts",
      "execute_assigned_workouts",
      "receive_coaching_touchpoints"
    ],
    "allowances" => %{
      "coaching_touchpoints" => %{"limit" => "unlimited", "period" => "calendar_month"}
    }
  }

  @unlimited_visits_plan %{
    "entitlement_version" => 1,
    "channels" => ["in_person"],
    "capabilities" => ["book_classes", "execute_class_workouts"],
    "allowances" => %{"class_visits" => %{"limit" => "unlimited", "period" => "calendar_month"}}
  }

  @visits_plan %{
    "entitlement_version" => 1,
    "channels" => ["in_person"],
    "capabilities" => ["book_classes", "execute_class_workouts"],
    "allowances" => %{"class_visits" => %{"limit" => 8, "period" => "calendar_month"}}
  }

  @class_only_plan %{
    "entitlement_version" => 1,
    "channels" => ["in_person"],
    "capabilities" => ["book_classes", "execute_class_workouts"],
    "allowances" => %{}
  }

  # Nicknames hold at most 30 characters: the unique suffix always fits.
  defp handle(prefix) do
    suffix = "_#{System.unique_integer([:positive])}"
    String.slice(prefix, 0, 30 - String.length(suffix)) <> suffix
  end

  defp tenant(name) do
    admin = admin_fixture(%{nickname: handle("#{name}_admin")})
    {:ok, organization} = Organizations.create_organization(%{name: "#{name} Gym"})
    add_membership(organization, admin, :owner)
    {:ok, context} = Organizations.resolve_tenant_context(admin, organization.slug)
    %{admin: admin, organization: organization, context: context}
  end

  defp add_membership(organization, user, role) do
    {:ok, _membership} =
      Organizations.add_membership(%{
        organization_id: organization.id,
        user_id: user.id,
        role: role,
        status: :active,
        joined_at: DateTime.utc_now()
      })

    user
  end

  defp member(gym, nickname, plan) do
    %{nickname: handle(nickname), role: :member}
    |> user_fixture()
    |> then(&add_membership(gym.organization, &1, :member))
    |> then(&give_package(gym, &1, plan))
  end

  defp give_package(%{context: context}, user, plan) do
    {:ok, package} =
      Finance.create_package(context, %{
        code: "adr201-#{System.unique_integer([:positive])}",
        name: "ADR-201 package",
        family: "hybrid",
        billing_period: "monthly",
        params: plan
      })

    {:ok, membership} =
      Finance.upsert_membership(context, user.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "admin_created"
      })

    {:ok, _subscription} =
      Finance.assign_package(context, membership.id, package.id, %{starts_on: Date.utc_today()})

    user
  end

  defp booked_class(%{context: context}, workout, members) do
    class_type = class_type_fixture(%{tenant_context: context})

    slot =
      slot_fixture(workout, %{
        tenant_context: context,
        class_type_id: class_type.id,
        auto_approve: true,
        scheduled_at: DateTime.utc_now() |> DateTime.add(2 * 3600) |> DateTime.truncate(:second)
      })

    Enum.each(members, fn member ->
      {:ok, _booking} = Scheduling.submit_auto_approved_booking(context, member.id, slot.id)
    end)

    slot
  end

  defp program_many(conn, gym, body) do
    conn
    |> recycle()
    |> put_bearer_token(gym.admin)
    |> post("/api/org/#{gym.organization.slug}/admin/users/programming", Jason.encode!(body))
  end

  defp by_user(results), do: Map.new(results, &{&1["user_id"], &1})

  test "a class variant for several attendees gives each their own copy in their own folder", %{
    conn: conn
  } do
    gym = tenant("grp_variant")
    anna = member(gym, "grp_anna", @programming_plan)
    babis = member(gym, "grp_babis", @programming_plan)
    class_wod = workout_fixture(gym.admin, %{title: "Class WOD", tenant_context: gym.context})
    slot = booked_class(gym, class_wod, [anna, babis])
    day = slot.scheduled_at |> DateTime.to_date() |> Date.to_iso8601()

    results =
      conn
      |> program_many(gym, %{
        user_ids: [anna.id, babis.id],
        scheduled_for: day,
        slot_id: slot.id,
        copy_source: true,
        mode: "class_variant"
      })
      |> json_response(200)
      |> Map.fetch!("results")

    assert Enum.map(results, & &1["user_id"]) == [anna.id, babis.id]
    assert Enum.all?(results, &(&1["status"] == "ok" and &1["mode"] == "class_variant"))

    [first, second] = results
    assert first["workout"]["id"] != second["workout"]["id"]
    assert first["workout"]["folder_id"] != second["workout"]["folder_id"]
    assert first["workout"]["source_workout_id"] == class_wod.id
    assert first["association"]["source_slot_id"] == slot.id
    assert first["association"]["assignment_kind"] == "class_variant"

    # The class keeps its own workout for everyone.
    assert Scheduling.get_slot(gym.context, slot.id).master_workout_id == class_wod.id

    variant_owners =
      gym.context
      |> Palee.Workouts.list_class_variants([slot.id], nil)
      |> Enum.map(& &1.assignee_id)
      |> Enum.sort()

    assert variant_owners == Enum.sort([anna.id, babis.id])
  end

  test "one person failing does not undo the others; each failure names its code", %{conn: conn} do
    gym = tenant("grp_partial")
    entitled = member(gym, "grp_entitled", @programming_plan)
    plain = member(gym, "grp_plain", @class_only_plan)
    not_booked = member(gym, "grp_not_booked", @programming_plan)
    class_wod = workout_fixture(gym.admin, %{title: "Partial WOD", tenant_context: gym.context})
    slot = booked_class(gym, class_wod, [entitled, plain])
    day = slot.scheduled_at |> DateTime.to_date() |> Date.to_iso8601()

    results =
      conn
      |> program_many(gym, %{
        user_ids: [plain.id, entitled.id, not_booked.id],
        scheduled_for: day,
        slot_id: slot.id,
        copy_source: true,
        mode: "class_variant"
      })
      |> json_response(200)
      |> Map.fetch!("results")
      |> by_user()

    assert results[entitled.id]["status"] == "ok"
    # ADR-785: a class variant is the class's; a class-only package is enough.
    assert results[plain.id]["status"] == "ok"

    assert %{"status" => "error", "code" => "slot_not_booked_by_member"} =
             results[not_booked.id]

    owners =
      gym.context
      |> Palee.Workouts.list_class_variants([slot.id], nil)
      |> Enum.map(& &1.assignee_id)
      |> Enum.sort()

    assert owners == Enum.sort([entitled.id, plain.id])
  end

  # ADR-805 (ANR, 2026-11-28): a member's own WOD for a day follows a class
  # booking's rules, not online programming's.
  test "a member's own day WOD uses one class visit, none on a booked day, and needs a package",
       %{conn: conn} do
    gym = tenant("grp_personal_gate")
    unlimited = member(gym, "grp_personal_plain", @unlimited_visits_plan)
    # A package without class visits does not cover it either.
    no_visits = member(gym, "grp_personal_novisits", @class_only_plan)
    counted = member(gym, "grp_personal_counted", @visits_plan)
    booked = member(gym, "grp_personal_booked", @visits_plan)

    nobody =
      %{nickname: handle("grp_personal_nobody"), role: :member}
      |> user_fixture()
      |> then(&add_membership(gym.organization, &1, :member))

    wod = workout_fixture(gym.admin, %{title: "Personal gate WOD", tenant_context: gym.context})
    class_wod = workout_fixture(gym.admin, %{title: "Class WOD", tenant_context: gym.context})
    slot = booked_class(gym, class_wod, [booked])
    day = gym.context |> Organizations.local_date(slot.scheduled_at) |> Date.to_iso8601()

    visits = fn user ->
      Finance.get_effective_entitlement(gym.context, user.id).allowances.class_visits.committed
    end

    booked_before = visits.(booked)

    results =
      conn
      |> program_many(gym, %{
        user_ids: [unlimited.id, counted.id, booked.id, nobody.id, no_visits.id],
        master_workout_id: wod.id,
        scheduled_for: day,
        copy_source: true,
        mode: "personal"
      })
      |> json_response(200)
      |> Map.fetch!("results")
      |> by_user()

    for user <- [unlimited, counted, booked] do
      assert %{"status" => "ok", "mode" => "personal"} = results[user.id]
    end

    # No booking that day: the WOD takes the visit a booking would.
    assert visits.(counted) == 1
    # A class booked that day already used its visit.
    assert visits.(booked) == booked_before

    assert %{"status" => "error", "code" => "member_wod_not_covered", "params" => params} =
             results[nobody.id]

    assert params["nickname"] == nobody.nickname
    assert params["date"] == day

    assert %{"code" => "member_wod_not_covered", "params" => %{"reason" => reason}} =
             results[no_visits.id]

    assert reason == "finance_allowance_not_included"
  end

  # ANR (2026-11-29): deleting a member's day WOD gives its class visit back.
  test "deleting a member's day WOD returns the class visit it used", %{conn: conn} do
    gym = tenant("grp_return")
    counted = member(gym, "grp_return_counted", @visits_plan)
    wod = workout_fixture(gym.admin, %{title: "Return WOD", tenant_context: gym.context})
    day = gym.context |> Organizations.local_today() |> Date.to_iso8601()

    visits = fn ->
      Finance.get_effective_entitlement(gym.context, counted.id).allowances.class_visits.committed
    end

    %{"association" => %{"id" => assignment_id}} =
      conn
      |> program_many(gym, %{
        user_ids: [counted.id],
        master_workout_id: wod.id,
        scheduled_for: day,
        copy_source: true,
        mode: "personal"
      })
      |> json_response(200)
      |> Map.fetch!("results")
      |> hd()

    assert visits.() == 1

    assert conn
           |> recycle()
           |> put_bearer_token(gym.admin)
           |> delete("/api/org/#{gym.organization.slug}/admin/assigned-workouts/#{assignment_id}")
           |> response(204)

    assert visits.() == 0

    # The visit can be used again, and a second removal changes nothing.
    assert {:ok, 0} =
             Finance.return_finalized_entitlement(
               gym.context,
               counted.id,
               "workouts",
               assignment_id,
               :class_visits,
               %{idempotency_key: "again"}
             )

    assert visits.() == 0
  end

  # ADR-998 (ANR 2026-12-03): adding a member to an existing assignment
  # follows the same rule as a new one (a class visit), uses that visit, and
  # gives it back when they are taken off again.
  test "adding a member to an assignment uses a class visit, like a new one", %{conn: conn} do
    gym = tenant("grp_edit_add")
    first = member(gym, "grp_edit_first", @visits_plan)
    added = member(gym, "grp_edit_added", @visits_plan)
    wod = workout_fixture(gym.admin, %{title: "Edit WOD", tenant_context: gym.context})
    day = gym.context |> Organizations.local_today() |> Date.to_iso8601()
    base = "/api/org/#{gym.organization.slug}/admin/assigned-workouts"

    visits = fn person ->
      Finance.get_effective_entitlement(gym.context, person.id).allowances.class_visits.committed
    end

    admin = fn -> conn |> recycle() |> put_bearer_token(gym.admin) end

    %{"id" => assignment_id} =
      admin.()
      |> post(base, %{master_workout_id: wod.id, athlete_ids: [first.id], scheduled_for: day})
      |> json_response(201)
      |> then(&(&1["assignment"] || &1))

    assert visits.(added) == 0

    assert admin.()
           |> patch("#{base}/#{assignment_id}", %{
             athlete_ids: [first.id, added.id],
             scheduled_for: day
           })
           |> json_response(200)

    assert visits.(added) == 1
    assert visits.(first) == 1

    assert admin.()
           |> patch("#{base}/#{assignment_id}", %{athlete_ids: [first.id], scheduled_for: day})
           |> json_response(200)

    assert visits.(added) == 0
  end

  test "duplicate ids are programmed once; an empty or oversized list is refused", %{conn: conn} do
    gym = tenant("grp_dedupe")
    anna = member(gym, "grp_dedupe_anna", @programming_plan)
    wod = workout_fixture(gym.admin, %{title: "Personal WOD", tenant_context: gym.context})
    day = Date.utc_today() |> Date.add(1) |> Date.to_iso8601()

    body = %{
      master_workout_id: wod.id,
      scheduled_for: day,
      copy_source: true,
      mode: "personal"
    }

    assert [%{"user_id" => user_id, "status" => "ok", "mode" => "personal"}] =
             conn
             |> program_many(gym, Map.put(body, :user_ids, [anna.id, anna.id]))
             |> json_response(200)
             |> Map.fetch!("results")

    assert user_id == anna.id

    assert conn
           |> program_many(gym, Map.put(body, :user_ids, []))
           |> json_response(422)

    too_many = Enum.map(1..51, fn _ -> Ecto.UUID.generate() end)

    assert conn
           |> program_many(gym, Map.put(body, :user_ids, too_many))
           |> json_response(422)
  end

  test "the use case dedupes before capping and refuses more than 50 people" do
    gym = tenant("grp_cap")
    params = %{"scheduled_for" => Date.to_iso8601(Date.utc_today()), "mode" => "personal"}
    many = Enum.map(1..51, fn _ -> Ecto.UUID.generate() end)

    assert {:error, :too_many_users} =
             ProgramWorkoutForUsers.call(gym.context, gym.admin, many, params)

    assert {:error, :invalid_user_ids} =
             ProgramWorkoutForUsers.call(gym.context, gym.admin, [], params)

    unknown = Ecto.UUID.generate()
    repeated = List.duplicate(unknown, 60)

    assert {:ok, %{results: [%{user_id: ^unknown, status: "error", code: "not_found"}]}} =
             ProgramWorkoutForUsers.call(gym.context, gym.admin, repeated, params)
  end

  test "a coach with scope own programs only their own clients", %{conn: conn} do
    gym = tenant("grp_scope")
    client = member(gym, "grp_client", @programming_plan)
    stranger = member(gym, "grp_stranger", @programming_plan)
    wod = workout_fixture(gym.admin, %{title: "Scoped WOD", tenant_context: gym.context})

    coach =
      %{nickname: "grp_coach_#{System.unique_integer([:positive])}", role: :member}
      |> user_fixture()
      |> then(&add_membership(gym.organization, &1, :coach))

    {:ok, _relationship} =
      bypass_rls(fn ->
        Palee.Coaching.start_relationship(%{organization_id: gym.organization.id}, %{
          coach_user_id: coach.id,
          client_user_id: client.id,
          origin: "assigned"
        })
      end)

    results =
      conn
      |> program_many(%{gym | admin: coach}, %{
        user_ids: [client.id, stranger.id],
        master_workout_id: wod.id,
        scheduled_for: Date.utc_today() |> Date.add(1) |> Date.to_iso8601(),
        copy_source: true,
        mode: "personal"
      })
      |> json_response(200)
      |> Map.fetch!("results")
      |> by_user()

    assert results[client.id]["status"] == "ok"

    assert results[stranger.id] == %{
             "user_id" => stranger.id,
             "status" => "error",
             "code" => "not_your_client"
           }
  end
end
