defmodule Palee.Finance.Domain.PaymentModelPolicyTest do
  use ExUnit.Case, async: true

  alias Palee.Finance.Domain.PaymentModelPolicy

  # ADR-098: an add-on stands on a membership the member holds. The two
  # refusals tell the desk different things to do.
  defp held(id, package_id, type \\ "membership", base_id \\ nil) do
    %{
      id: id,
      membership_package_id: package_id,
      base_subscription_id: base_id,
      params_snapshot: %{"package_type" => type}
    }
  end

  test "no membership at all asks for one first" do
    assert {:error, :add_on_base_required} = PaymentModelPolicy.add_on_base([], "all")

    # Another add-on is no base either.
    assert {:error, :add_on_base_required} =
             PaymentModelPolicy.add_on_base([held("s1", "p1", "add_on", "s0")], "all")
  end

  test "a membership the add-on does not go with is told apart" do
    assert {:error, :add_on_base_incompatible} =
             PaymentModelPolicy.add_on_base([held("s1", "open")], ["unlimited"])

    assert {:error, :add_on_base_incompatible} =
             PaymentModelPolicy.add_on_base([held("s1", "open")], "all", "other")
  end

  test "attaches to the first compatible membership, or the one asked for" do
    subscriptions = [held("s1", "open"), held("s2", "unlimited")]

    assert {:ok, %{id: "s2"}} = PaymentModelPolicy.add_on_base(subscriptions, ["unlimited"])
    assert {:ok, %{id: "s1"}} = PaymentModelPolicy.add_on_base(subscriptions, "all")
    assert {:ok, %{id: "s2"}} = PaymentModelPolicy.add_on_base(subscriptions, "all", "s2")
  end
end
