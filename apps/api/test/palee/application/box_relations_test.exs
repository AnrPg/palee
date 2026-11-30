defmodule Palee.Application.BoxRelationsTest do
  @moduledoc """
  ADR-871: the relation with a box (Μέλος box, Online αθλητής, both). The
  person changes it at once when their packages cover it, otherwise asks
  the staff; the packages move it; an online athlete books no classes.
  """
  use Palee.DataCase, async: false

  alias Palee.Application.{BoxRelations, SubmitBooking}
  alias Palee.{Finance, Organizations, Repo}
  alias Palee.Notifications.Notification
  alias Palee.TestFixtures

  import Ecto.Query

  @classes %{
    "entitlement_version" => 1,
    "channels" => ["in_person"],
    "capabilities" => ["book_classes", "execute_class_workouts"]
  }

  @online %{
    "entitlement_version" => 1,
    "channels" => ["personal_programming"],
    "capabilities" => ["execute_assigned_workouts"]
  }

  setup do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    owner = TestFixtures.admin_fixture()

    {:ok, organization} =
      Organizations.create_organization(%{
        name: "Relation Box #{System.unique_integer([:positive])}"
      })

    owner_context = join_gym(organization, owner, :owner)
    client = TestFixtures.user_fixture()
    client_context = join_gym(organization, client, :member)

    %{
      organization: organization,
      owner: owner,
      owner_context: owner_context,
      client: client,
      client_context: client_context
    }
  end

  defp join_gym(organization, user, role) do
    {:ok, _membership} =
      Organizations.add_membership(%{
        organization_id: organization.id,
        user_id: user.id,
        role: role,
        status: :active,
        joined_at: DateTime.utc_now()
      })

    {:ok, context} = Organizations.resolve_tenant_context(user, organization.slug)
    context
  end

  defp package(owner_context, params) do
    {:ok, package} =
      Finance.create_package(owner_context, %{
        code: "relation-#{System.unique_integer([:positive])}",
        name: if(params == @online, do: "Online", else: "Classes"),
        family: "hybrid",
        billing_period: "monthly",
        params: params
      })

    package
  end

  defp give(owner_context, user, params, starts_on \\ Date.add(Date.utc_today(), -1)) do
    {:ok, membership} =
      Finance.upsert_membership(owner_context, user.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "admin_created"
      })

    {:ok, subscription} =
      Finance.assign_package(owner_context, membership.id, package(owner_context, params).id, %{
        starts_on: starts_on
      })

    {membership, subscription}
  end

  defp roles(organization, user), do: Organizations.member_roles(organization.id, user.id)

  defp notifications(user_id, type) do
    Oban.drain_queue(queue: :notifications, with_safety: false)

    Repo.all(
      from n in Notification,
        where: n.user_id == ^user_id and n.type == ^type,
        select: n
    )
  end

  defp slot(owner, owner_context) do
    class_type = TestFixtures.class_type_fixture(%{tenant_context: owner_context})
    workout = TestFixtures.workout_fixture(owner, %{tenant_context: owner_context})

    TestFixtures.slot_fixture(workout, %{
      tenant_context: owner_context,
      class_type_id: class_type.id,
      auto_approve: true
    })
  end

  test "an online athlete only books no classes", ctx do
    {:ok, _} = Organizations.set_membership_roles(ctx.owner_context, ctx.client.id, [:athlete])
    slot = slot(ctx.owner, ctx.owner_context)

    assert {:error, :online_athlete_books_no_classes} =
             SubmitBooking.call(ctx.client_context, ctx.client, slot.id)
  end

  describe "the packages move the relation" do
    test "an online package makes a member an online athlete, and they are told", ctx do
      give(ctx.owner_context, ctx.client, @online)

      assert roles(ctx.organization, ctx.client) == [:athlete]
      assert [notification] = notifications(ctx.client.id, :box_relation_changed)
      assert notification.payload["relation"] == "athlete"
    end

    test "classes and online together make both", ctx do
      give(ctx.owner_context, ctx.client, @online)
      give(ctx.owner_context, ctx.client, @classes)

      assert roles(ctx.organization, ctx.client) == [:member, :athlete]
    end

    test "staff keep their staff roles", ctx do
      {:ok, _} =
        Organizations.set_membership_roles(ctx.owner_context, ctx.client.id, [:coach, :member])

      give(ctx.owner_context, ctx.client, @online)

      assert roles(ctx.organization, ctx.client) == [:coach, :athlete]
    end

    test "a package that starts later moves nothing yet", ctx do
      give(ctx.owner_context, ctx.client, @online, Date.add(Date.utc_today(), 10))

      assert roles(ctx.organization, ctx.client) == [:member]
    end
  end

  describe "the person changes it" do
    test "covered by an active package, it applies at once", ctx do
      give(ctx.owner_context, ctx.client, @online)
      give(ctx.owner_context, ctx.client, @classes)
      assert roles(ctx.organization, ctx.client) == [:member, :athlete]

      assert {:ok, %{outcome: "changed", box: box}} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "member")

      assert box.relation == "member"
      assert roles(ctx.organization, ctx.client) == [:member]
    end

    test "not covered, it waits for the staff, who accept it", ctx do
      package(ctx.owner_context, @online)

      assert {:ok, %{outcome: "requested", box: box}} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "both")

      assert box.request.status == "requested"
      assert roles(ctx.organization, ctx.client) == [:member]
      assert [_] = notifications(ctx.owner.id, :box_relation_requested)

      assert {:error, :box_relation_request_open} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "athlete")

      assert [request] = BoxRelations.list(ctx.owner_context)
      assert request.person.id == ctx.client.id

      assert {:ok, %{status: "applied"}} =
               BoxRelations.decide(ctx.owner_context, request.id, "accept")

      assert roles(ctx.organization, ctx.client) == [:member, :athlete]
      assert [] = BoxRelations.list(ctx.owner_context)

      assert {:error, :box_relation_request_closed} =
               BoxRelations.decide(ctx.owner_context, request.id, "decline")
    end

    test "a declined request changes nothing and tells the person", ctx do
      package(ctx.owner_context, @online)
      {:ok, _} = BoxRelations.change(ctx.client, ctx.organization.slug, "athlete")
      [request] = BoxRelations.list(ctx.owner_context)

      assert {:ok, %{status: "declined"}} =
               BoxRelations.decide(ctx.owner_context, request.id, "decline")

      assert roles(ctx.organization, ctx.client) == [:member]
      assert [_] = notifications(ctx.client.id, :box_relation_request_declined)
    end

    test "the person withdraws their request", ctx do
      package(ctx.owner_context, @online)
      {:ok, _} = BoxRelations.change(ctx.client, ctx.organization.slug, "athlete")

      assert {:ok, %{box: %{request: nil}}} =
               BoxRelations.cancel(ctx.client, ctx.organization.slug)

      assert [] = BoxRelations.list(ctx.owner_context)
    end

    test "online needs a box that offers it", ctx do
      assert [%{offers_online: false, relation: "member"}] = BoxRelations.mine(ctx.client)

      assert {:error, :box_relation_not_offered} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "athlete")
    end

    test "the same relation, or a box one is not a client of, is refused", ctx do
      assert {:error, :box_relation_unchanged} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "member")

      assert {:error, :invalid_box_relation} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "owner")

      assert {:error, :not_found} = BoxRelations.change(ctx.client, "no-such-box", "member")
    end

    test "after the bookings, the change waits for the day after the last class", ctx do
      give(ctx.owner_context, ctx.client, @online)
      give(ctx.owner_context, ctx.client, @classes)
      slot = slot(ctx.owner, ctx.owner_context)
      assert {:ok, _booking} = SubmitBooking.call(ctx.client_context, ctx.client, slot.id)

      assert {:ok, %{outcome: "scheduled", box: box}} =
               BoxRelations.change(ctx.client, ctx.organization.slug, "athlete",
                 after_bookings: true
               )

      assert %Date{} = starts_on = box.request.starts_on
      assert roles(ctx.organization, ctx.client) == [:member, :athlete]

      BoxRelations.apply_due(%{organization_id: ctx.organization.id}, Date.add(starts_on, -1))
      assert roles(ctx.organization, ctx.client) == [:member, :athlete]

      BoxRelations.apply_due(%{organization_id: ctx.organization.id}, starts_on)
      assert roles(ctx.organization, ctx.client) == [:athlete]
    end
  end
end
