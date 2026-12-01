defmodule Palee.Finance.PackageDeleteCopyTypeTest do
  # ADR-920: a package nobody ever held is deleted for good; a copy is a new
  # package with every setting of the original; a type change reaches the
  # holders only by moving them from their next period.
  use Palee.DataCase

  alias Palee.{Finance, Organizations}
  alias Palee.Finance.{MembershipPackage, MembershipPackageSubscription, PackageTermsStore}
  alias Palee.Finance.Domain.PackageTypeChange
  alias Palee.Finance.SubscriptionTermUpdate
  alias Palee.TestFixtures

  setup do
    owner = TestFixtures.admin_fixture()

    {:ok, organization} =
      Organizations.create_organization(%{name: "Delete #{System.unique_integer([:positive])}"})

    {:ok, _membership} =
      Organizations.add_membership(%{
        organization_id: organization.id,
        user_id: owner.id,
        role: :owner,
        status: :active,
        joined_at: DateTime.utc_now()
      })

    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])
    Repo.query!("SELECT set_config($1, $2, false)", ["app.user_id", owner.id])

    %{owner: owner}
  end

  defp membership_package(name) do
    {:ok, package} =
      Finance.create_package(%{
        name: name,
        package_type: "membership",
        billing_period: "monthly",
        base_price_cents: 5000,
        fields: %{"terms.auto_renew" => true, "group_classes.included" => true}
      })

    package
  end

  defp add_on_package(name) do
    {:ok, package} =
      Finance.create_package(%{
        name: name,
        package_type: "add_on",
        billing_period: "with_base",
        base_price_cents: 1500
      })

    package
  end

  defp member do
    user = TestFixtures.user_fixture(%{role: :member})

    {:ok, membership} =
      Finance.upsert_membership(user.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "direct"
      })

    {user, membership}
  end

  defp stored(subscription), do: Repo.get!(MembershipPackageSubscription, subscription.id)

  describe "delete" do
    test "a package nobody ever held is deleted and leaves the lists of other packages" do
      doomed = membership_package("Doomed")

      {:ok, add_on} =
        Finance.create_package(%{
          name: "Sauna",
          package_type: "add_on",
          billing_period: "with_base",
          fields: %{"terms.compatible_package_ids" => [doomed.id]}
        })

      assert {:ok, %{deletable: true, current_count: 0}} = finance_usage(doomed.id)
      assert {:ok, %{id: id}} = Palee.Finance.FinanceStore.delete_package(doomed.id)
      assert id == doomed.id
      assert is_nil(Repo.get(MembershipPackage, doomed.id))

      fields = Repo.get!(MembershipPackage, add_on.id).params["fields"]
      assert fields["terms.compatible_package_ids"] == []
    end

    test "a package someone holds or held stays, and says who and how much" do
      package = membership_package("Kept")
      {user, membership} = member()
      {:ok, _subscription} = Finance.assign_package(membership.id, package.id, %{})

      assert {:error, {:package_in_use, usage}} =
               Palee.Finance.FinanceStore.delete_package(package.id)

      refute usage.deletable
      assert usage.current_count == 1
      assert usage.current_user_ids == [user.id]
      assert usage.invoice_count >= 1
      assert Repo.get(MembershipPackage, package.id)
    end
  end

  describe "copy" do
    test "a copy is a new package that carries the settings the form does not" do
      original = membership_package("Original")

      original
      |> then(&Repo.get!(MembershipPackage, &1.id))
      |> Ecto.Changeset.change(
        sold_online: true,
        sold_online_chosen_at: DateTime.utc_now(),
        audience: "own",
        tax_category: nil
      )
      |> Repo.update!()

      assert {:ok, copy} =
               Finance.create_package(%{
                 name: "Original (αντίγραφο)",
                 package_type: "membership",
                 billing_period: "monthly",
                 base_price_cents: 5000,
                 copy_of: original.id
               })

      stored_copy = Repo.get!(MembershipPackage, copy.id)
      assert stored_copy.id != original.id
      assert stored_copy.code != original.code
      assert stored_copy.sold_online
      assert stored_copy.audience == "own"
    end

    test "a copy of a package that is gone is refused" do
      assert {:error, :package_copy_source_not_found} =
               Finance.create_package(%{
                 name: "Orphan",
                 package_type: "membership",
                 billing_period: "monthly",
                 copy_of: Ecto.UUID.generate()
               })
    end
  end

  describe "type change" do
    test "outcomes per holder" do
      on = ~D[2027-01-01]
      assert PackageTypeChange.outcome("add_on", "membership", false, on) == :switch
      assert PackageTypeChange.outcome("membership", "add_on", true, on) == :switch
      assert PackageTypeChange.outcome("membership", "add_on", false, on) == :needs_base
      assert PackageTypeChange.outcome("membership", "class_pack", true, on) == :keeps
      assert PackageTypeChange.outcome("class_pack", "membership", true, on) == :keeps
      assert PackageTypeChange.outcome("membership", "add_on", false, nil) == :keeps
    end

    test "a subscription that becomes an add-on: who has a base moves, who has none is named",
         %{owner: owner} do
      base = membership_package("Base")
      becoming = membership_package("Becoming")

      {_with_base_user, with_base} = member()
      {:ok, _base_sub} = Finance.assign_package(with_base.id, base.id, %{})
      {:ok, moving} = Finance.assign_package(with_base.id, becoming.id, %{})

      {_alone_user, alone} = member()
      {:ok, lonely} = Finance.assign_package(alone.id, becoming.id, %{})

      params = %{
        "name" => "Becoming",
        "package_type" => "add_on",
        "billing_period" => "with_base"
      }

      assert {:ok, preview} = PackageTermsStore.preview(becoming.id, params)
      assert preview.needs_choice
      outcomes = Map.new(preview.type_change.holders, &{&1.subscription_id, &1.outcome})
      assert outcomes[moving.id] == "switch"
      assert outcomes[lonely.id] == "needs_base"

      assert {:ok, %{notices: [notice]}} =
               PackageTermsStore.update(
                 becoming.id,
                 params,
                 %{apply_to: "active", excluded_subscription_ids: []},
                 owner.id
               )

      assert notice.subscription_id == moving.id

      [update] =
        Repo.all(from(u in SubscriptionTermUpdate, where: u.subscription_id == ^moving.id))

      assert update.fields == %{"package_type" => "add_on"}

      # Nothing changes before the day; on the day the holder takes the add-on.
      refute PackageTermsStore.apply_due(moving.id, Date.add(update.effective_on, -1))
      assert PackageTermsStore.apply_due(moving.id, update.effective_on)

      moved = stored(moving)
      assert moved.params_snapshot["package_type"] == "add_on"
      refute is_nil(moved.base_subscription_id)

      # The member with no base keeps their subscription as it is.
      assert stored(lonely).params_snapshot["package_type"] == "membership"

      assert Repo.all(from(u in SubscriptionTermUpdate, where: u.subscription_id == ^lonely.id)) ==
               []
    end

    test "«Μόνο για νέα»: holders keep the type they bought", %{owner: owner} do
      add_on_base = membership_package("Under")
      add_on = add_on_package("Open gym")
      {_user, membership} = member()
      {:ok, _base} = Finance.assign_package(membership.id, add_on_base.id, %{})
      {:ok, held} = Finance.assign_package(membership.id, add_on.id, %{})

      params = %{
        "name" => "Open gym",
        "package_type" => "membership",
        "billing_period" => "monthly"
      }

      assert {:error, :package_terms_choice_required} =
               PackageTermsStore.update(add_on.id, params, %{apply_to: nil}, owner.id)

      assert {:ok, %{notices: []}} =
               PackageTermsStore.update(add_on.id, params, %{apply_to: "new_only"}, owner.id)

      assert Finance.get_package(add_on.id).package_type == "membership"
      assert stored(held).params_snapshot["package_type"] == "add_on"
    end
  end

  test "an add-on that becomes a subscription moves from its base's next period",
       %{owner: owner} do
    base = membership_package("Under it")
    add_on = add_on_package("Open gym plus")
    {_user, membership} = member()
    {:ok, _base} = Finance.assign_package(membership.id, base.id, %{})
    {:ok, held} = Finance.assign_package(membership.id, add_on.id, %{})

    params = %{
      "name" => "Open gym plus",
      "package_type" => "membership",
      "billing_period" => "monthly"
    }

    assert {:ok, %{notices: [_notice]}} =
             PackageTermsStore.update(add_on.id, params, %{apply_to: "active"}, owner.id)

    [update] = Repo.all(from(u in SubscriptionTermUpdate, where: u.subscription_id == ^held.id))
    assert PackageTermsStore.apply_due(held.id, update.effective_on)

    moved = stored(held)
    assert moved.params_snapshot["package_type"] == "membership"
    assert moved.billing_period_snapshot == "monthly"
    assert is_nil(moved.base_subscription_id)
    assert moved.charges_from == update.effective_on
  end

  defp finance_usage(id), do: Palee.Finance.FinanceStore.package_usage(id)
end
