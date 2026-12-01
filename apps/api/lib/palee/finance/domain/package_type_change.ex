defmodule Palee.Finance.Domain.PackageTypeChange do
  @moduledoc """
  ADR-920: what a change of a package's type means for each member who
  holds it. Pure rules; `EctoPackageTermsStore` locks, reads and writes.

  A purchase keeps the type it was bought as (ADR-770 snapshot), so a type
  change never reaches a holder by itself. With «Και για όσους το έχουν
  τώρα» a holder moves to the package as it is then, from the start of
  their next period (nothing already charged changes). Only a move between
  a subscription and an add-on can happen that way:

    * `:switch` – moves at the start of the next period.
    * `:needs_base` – would become an add-on with no subscription under it;
      staff may move them to another package (one by one or together).
    * `:keeps` – keeps what they bought until it ends: a visit pack, a
      trial, a drop-in or personal training is paid once; a shared or
      company package has its own people; or nothing renews any more.
  """

  @movable ~w(membership add_on)

  @type outcome :: :switch | :needs_base | :keeps

  @doc """
  The outcome for one holder whose own subscription is `held_type`, when
  the package becomes `to_type`. `has_base?`: the member holds another
  subscription an add-on could stand on. `next_on`: the start of their next
  period, or `nil` when there is none.
  """
  @spec outcome(String.t(), String.t(), boolean(), Date.t() | nil) :: outcome()
  def outcome(held_type, to_type, has_base?, next_on) do
    cond do
      held_type == to_type -> :keeps
      held_type not in @movable or to_type not in @movable -> :keeps
      is_nil(next_on) -> :keeps
      to_type == "add_on" and not has_base? -> :needs_base
      true -> :switch
    end
  end

  @doc "The key a pending update carries when it moves a holder to the new type."
  def update_key, do: "package_type"

  @doc "Whether a pending subscription update is a move to another type."
  def move?(%{} = fields), do: Map.has_key?(fields, update_key())
  def move?(_fields), do: false
end
