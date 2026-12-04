defmodule Palee.Application.TenantDataContexts do
  @moduledoc """
  Bounded contexts that own tenant data, ordered for purge (ADR-117).

  Each module exposes `tenant_data_policy/0`, `tenant_data_inventory/1`,
  `export_tenant_data/2` and `purge_tenant_data/1` through its public API.
  Organizations is exported like the others but purged last, by deleting the
  organization row in `Organizations.complete_organization_purge/3`.
  """

  alias Palee.{
    Access,
    ActivityLog,
    AiUsage,
    Analytics,
    Appointments,
    Automations,
    Body,
    BoxData,
    BoxScreens,
    BoxSite,
    Buddies,
    Channels,
    CoachPay,
    Coaching,
    Community,
    Content,
    ContentTranslations,
    Devices,
    Documents,
    Execution,
    Facility,
    Feedback,
    Finance,
    Fiscal,
    Gamification,
    Housekeeping,
    Imports,
    Integrations,
    Inventory,
    Journal,
    Leads,
    Media,
    Mentions,
    Messaging,
    Notifications,
    Nutrition,
    Pantheon,
    Payments,
    Perks,
    Programmes,
    Ranks,
    Referrals,
    Retention,
    ReviewAsks,
    Scaling,
    Scheduling,
    Seasons,
    Setup,
    Shop,
    Spaces,
    Trials,
    Undo,
    Wallet,
    Wellbeing,
    Wellness,
    Workouts
  }

  alias Palee.TenantData.Domain.RetentionReview

  @purgeable [
    ActivityLog,
    Undo,
    BoxData,
    Integrations,
    Access,
    BoxScreens,
    BoxSite,
    ContentTranslations,
    ReviewAsks,
    AiUsage,
    Imports,
    Scaling,
    Analytics,
    Mentions,
    Community,
    Media,
    Notifications,
    Automations,
    Retention,
    Leads,
    Execution,
    Pantheon,
    Journal,
    Body,
    Buddies,
    Feedback,
    Wellbeing,
    Wellness,
    Devices,
    Channels,
    Ranks,
    Messaging,
    Gamification,
    Wallet,
    Documents,
    Perks,
    Seasons,
    Setup,
    Shop,
    Programmes,
    Trials,
    Referrals,
    CoachPay,
    Payments,
    Fiscal,
    Finance,
    Scheduling,
    Workouts,
    Coaching,
    Nutrition,
    Content,
    Housekeeping,
    Inventory,
    Appointments,
    Spaces,
    Facility
  ]

  @doc "Purgeable contexts as `{module, policy}` in dependency order (dependents first)."
  def purge_sequence do
    @purgeable
    |> Enum.map(&{&1, &1.tenant_data_policy()})
    |> Enum.sort_by(fn {_module, policy} -> policy.purge_order end)
  end

  @doc "Policies of every purgeable context, in purge order."
  def policies, do: purge_sequence() |> Enum.map(&elem(&1, 1)) |> RetentionReview.purge_sequence()
end
