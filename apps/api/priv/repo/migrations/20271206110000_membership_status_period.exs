defmodule Palee.Repo.Migrations.MembershipStatusPeriod do
  @moduledoc """
  ANR (2026-12-06): every member status says until when it holds or since
  when the member stopped training.

  * `memberships.active_until`: while the member trains, the last day of the
    package that lasts longest; null when one renews or nothing ends.
  * `memberships.active_renews`: one of the packages the member trains on renews.
  * `memberships.inactive_since`: while the member no longer trains (expired,
    no package, cancelled), the first day without a package.

  The status refresh (on every change and in the daily job) fills them.
  """

  use Ecto.Migration

  def change do
    alter table(:memberships) do
      add :active_until, :date
      add :active_renews, :boolean, null: false, default: false
      add :inactive_since, :date
    end
  end
end
