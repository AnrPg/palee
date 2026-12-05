defmodule Palee.Repo.Migrations.MembershipExpiringDetail do
  @moduledoc """
  ANR (2026-12-05): «Λήγει σύντομα» follows the package that ends first, and
  the line under it says that the member holds others that last longer.

  * `memberships.expiring_on`: while the status shown is `expiring`, the
    last day of the package that ends first; null otherwise.
  * `memberships.expiring_later_until`: the last day of the member's other
    packages that last longer, when none of them renews.
  * `memberships.expiring_later_renews`: one of those other packages renews.

  The status refresh (on every change and in the daily job) fills them.
  """

  use Ecto.Migration

  def change do
    alter table(:memberships) do
      add :expiring_on, :date
      add :expiring_later_until, :date
      add :expiring_later_renews, :boolean, null: false, default: false
    end
  end
end
