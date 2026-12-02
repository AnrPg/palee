defmodule Palee.Application.WodArchiveTest do
  @moduledoc "ADR-920: when members see a class's WOD, and their «Αρχείο WOD»."
  use Palee.DataCase, async: false
  use Oban.Testing, repo: Palee.Repo

  alias Palee.Application.{
    ChangeClassState,
    ClassWodReveal,
    GetScheduleCalendar,
    GetWodArchive,
    SubmitBooking,
    WithdrawBooking,
    WodArchiveArrangement
  }

  alias Palee.{Finance, Organizations}

  import Palee.TestFixtures

  setup do
    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    admin = admin_fixture()
    admin_context = tenant_context(admin, :owner)
    workout = workout_fixture(admin)

    {:ok, _settings} =
      Finance.update_finance_settings(%{
        entitlement_enforcement_mode: "enforce_managed",
        entitlement_timezone: "Europe/Athens",
        payment_reminder_interval_days: 7
      })

    %{admin: admin, admin_context: admin_context, workout: workout}
  end

  defp tenant_context(actor, role \\ nil) do
    {:ok, _membership} = Organizations.ensure_legacy_membership_for_migration(actor, role)

    {:ok, context} =
      Organizations.resolve_tenant_context(actor, Organizations.legacy_organization_slug())

    context
  end

  defp member_with(fields, package_type \\ "class_pack") do
    {:ok, package} =
      Finance.create_package(%{
        name: "Package #{System.unique_integer([:positive])}",
        package_type: package_type,
        fields: fields
      })

    user = user_fixture()
    context = tenant_context(user)

    {:ok, membership} =
      Finance.upsert_membership(user.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "direct"
      })

    {:ok, _subscription} = Finance.assign_package(membership.id, package.id, %{})
    {user, context}
  end

  @limited %{
    "group_classes.visits" => %{"limit" => 8, "period" => "subscription_period"},
    "booking.cancellation_cutoff_hours" => 1
  }

  defp hours_from_now(hours),
    do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.add(hours * 3600, :second)

  defp calendar_slot(context, member, slot) do
    params = %{"start_date" => slot.scheduled_at |> DateTime.to_date() |> Date.to_iso8601()}
    {:ok, %{slots: slots}} = GetScheduleCalendar.call(context, member, params)
    Enum.find(slots, &(&1.id == slot.id))
  end

  defp archive(member) do
    {:ok, archive} = GetWodArchive.call(Palee.Identity.UserContext.new(member), member)
    archive
  end

  test "a limited package opens a booked class's WOD only when free cancellation ends", %{
    workout: workout
  } do
    {member, context} = member_with(@limited)
    slot = slot_fixture(workout, %{auto_approve: true, scheduled_at: hours_from_now(3)})

    # Not booked: name and type only, no time.
    shown = calendar_slot(context, member, slot)
    assert shown.wod_reveal == %{state: "locked", opens_at: nil}
    assert shown.workout.title == workout.title
    refute Map.has_key?(shown.workout, :sections)
    refute ClassWodReveal.workout_open?(context, member.id, workout.id)

    # Booked: still locked, now with the moment it opens.
    {:ok, booking} = SubmitBooking.call(context, member, slot.id)
    shown = calendar_slot(context, member, slot)
    assert shown.wod_reveal.state == "locked"
    assert shown.wod_reveal.opens_at == DateTime.add(slot.scheduled_at, -3600, :second)

    assert [%{kind: "class", reveal: %{state: "locked"}, provider_id: provider_id}] =
             archive(member).items

    # Each provider names its slug, where the page reads the WOD's content.
    assert [%{organization_id: ^provider_id, slug: slug}] = archive(member).providers
    assert slug == Organizations.legacy_organization_slug()

    # Past the cutoff it opens.
    later = DateTime.add(slot.scheduled_at, -1800, :second)
    assert ClassWodReveal.workout_open?(context, member.id, workout.id, later)

    # A cancel takes the place, so it leaves the archive.
    {:ok, _withdrawn} = WithdrawBooking.call(context, member.id, booking.id)
    assert archive(member).items == []
  end

  test "unlimited visits see the WOD always, staff too", %{
    workout: workout,
    admin: admin,
    admin_context: admin_context
  } do
    # A recurring membership's preset: unlimited class visits.
    {member, context} = member_with(%{}, "membership")

    slot = slot_fixture(workout, %{auto_approve: true, scheduled_at: hours_from_now(3)})

    assert calendar_slot(context, member, slot).wod_reveal.state == "open"
    assert ClassWodReveal.workout_open?(context, member.id, workout.id)
    assert calendar_slot(admin_context, admin, slot).wod_reveal.state == "open"
  end

  test "a class the box cancels for everyone keeps its WOD for the people booked", %{
    workout: workout,
    admin_context: admin_context
  } do
    {member, context} = member_with(@limited)
    slot = slot_fixture(workout, %{auto_approve: true, scheduled_at: hours_from_now(5)})
    {:ok, _booking} = SubmitBooking.call(context, member, slot.id)

    assert {:ok, _summary} =
             ChangeClassState.call(admin_context, slot.id, %{"action" => "cancel"})

    assert [%{reveal: %{state: "open"}, class: %{cancelled: true}}] = archive(member).items
    assert ClassWodReveal.workout_open?(context, member.id, workout.id)
  end

  test "the person's folders, moves, copies and hidden items", %{workout: workout} do
    {member, context} = member_with(@limited)
    slot = slot_fixture(workout, %{auto_approve: true, scheduled_at: hours_from_now(5)})
    {:ok, _booking} = SubmitBooking.call(context, member, slot.id)
    user_context = Palee.Identity.UserContext.new(member)
    [%{key: key}] = archive(member).items

    {:ok, folder} = WodArchiveArrangement.create_folder(user_context, %{"name" => " Legs "})
    assert folder.name == "Legs"

    {:ok, %{placements: placements}} =
      WodArchiveArrangement.place(user_context, %{
        "keys" => [key],
        "folder_id" => folder.id,
        "mode" => "copy"
      })

    assert Enum.sort_by(placements, &to_string(&1.folder_id)) ==
             Enum.sort_by(
               [%{item_key: key, folder_id: nil}, %{item_key: key, folder_id: folder.id}],
               &to_string(&1.folder_id)
             )

    {:ok, %{placements: [%{folder_id: id}]}} =
      WodArchiveArrangement.place(user_context, %{"keys" => [key], "folder_id" => folder.id})

    assert id == folder.id

    {:ok, %{hidden: [%{item_key: ^key}]}} =
      WodArchiveArrangement.set_hidden(user_context, %{"keys" => [key], "hidden" => true})

    assert archive(member).hidden == [key]

    assert {:error, :bad_request} =
             WodArchiveArrangement.place(user_context, %{"keys" => ["nope"]})

    # Another person never reaches these folders.
    other = Palee.Identity.UserContext.new(user_fixture())

    assert {:error, :not_found} =
             WodArchiveArrangement.place(other, %{"keys" => [key], "folder_id" => folder.id})

    :ok = WodArchiveArrangement.delete_folder(user_context, folder.id)
    assert archive(member).folders == []
  end
end
