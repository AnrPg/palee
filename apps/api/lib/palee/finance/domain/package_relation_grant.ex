defmodule Palee.Finance.Domain.PackageRelationGrant do
  @moduledoc """
  ADR-871: which side of the relation with a box a package gives, pure.

    * `:member` – the package brings the person to the box: group classes
      (`book_classes`) or in-person training with a coach (the
      `personal_training` channel, what an independent coach sells «από κοντά»).
    * `:athlete` – online programming (the `personal_programming` channel).

  A package may give both, or neither (e.g. only shop credit or events); the
  relation with the box then does not move because of it.
  """

  alias Palee.Finance.Domain.EntitlementPlan

  @doc "The grants of a package's params (its snapshot on a subscription)."
  def of(params) do
    case EntitlementPlan.parse(params || %{}) do
      {:ok, plan} -> of_plan(plan)
      {:error, _reason} -> []
    end
  end

  @doc "The grants of a parsed plan."
  def of_plan(%EntitlementPlan{} = plan) do
    member? =
      MapSet.member?(plan.capabilities, :book_classes) or
        MapSet.member?(plan.channels, :personal_training)

    athlete? = MapSet.member?(plan.channels, :personal_programming)

    []
    |> then(&if(member?, do: [:member | &1], else: &1))
    |> then(&if(athlete?, do: &1 ++ [:athlete], else: &1))
  end

  @doc """
  The basis the relation follows: the active subscriptions' ids, sorted and
  joined. A change of it (a package started, ended, was removed or added) is
  what moves the relation; the same set keeps whatever staff set by hand.
  """
  def basis(subscription_ids) do
    subscription_ids |> Enum.map(&to_string/1) |> Enum.sort() |> Enum.join(",")
  end
end
