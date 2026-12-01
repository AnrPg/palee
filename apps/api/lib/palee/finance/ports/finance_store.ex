defmodule Palee.Finance.Ports.FinanceStore do
  @callback create_package(map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback update_package(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback retire_package(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback package_usage(Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  @callback delete_package(Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  @callback list_packages() :: [map()]
  @callback open_packages_online([Ecto.UUID.t()]) :: non_neg_integer()
  @callback get_package(Ecto.UUID.t()) :: map() | nil
  @callback upsert_membership(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback get_member_profile(Ecto.UUID.t()) :: map() | nil
  @doc """
  ADR-812: writes the client role a finance profile is held as
  (`memberships.user_type_snapshot`) after the person's box roles changed.
  Updates an existing profile only; returns how many rows changed.
  """
  @callback sync_user_type(Ecto.UUID.t(), String.t()) :: {:ok, non_neg_integer()}
  @callback search_member_summaries(map()) :: %{optional(Ecto.UUID.t()) => map()}
  @callback assign_package(Ecto.UUID.t(), Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback record_payment(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}

  # ADR-795: packages that wait for the member's first class or WOD.
  @doc "The waiting subscription a session starts (the one the ledger reserved), or nil."
  @callback waiting_subscription_for_session(Ecto.UUID.t(), String.t(), Ecto.UUID.t() | nil) ::
              Ecto.UUID.t() | nil
  @doc "Starts the waiting package, or puts it in review when it changed meanwhile."
  @callback begin_package_start(Ecto.UUID.t(), %{
              kind: String.t(),
              id: Ecto.UUID.t() | nil,
              on: Date.t()
            }) ::
              {:ok, {:started | :review, map()} | :not_waiting} | {:error, term()}
  @doc "«Το κατάλαβα»: starts a package in review today."
  @callback acknowledge_package_start(Ecto.UUID.t(), Ecto.UUID.t() | nil) ::
              {:ok, map()} | {:error, term()}
  @callback list_package_starts(map()) :: [map()]
  @callback list_waiting_user_ids() :: [{Ecto.UUID.t(), Ecto.UUID.t(), Date.t()}]
  @doc "ADR-795: the money questions the person chose not to see again on `day`."
  @callback confirmation_skips(Ecto.UUID.t(), Date.t()) :: [String.t()]
  @callback skip_confirmation(Ecto.UUID.t(), String.t(), Date.t()) :: :ok | {:error, term()}
  @callback create_receipt(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback receive_payment(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback create_manual_credit(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback apply_credit_to_payment(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback reverse_payment(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback reverse_credit_ledger_entry(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback reverse_credit_grant(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback get_invoice(Ecto.UUID.t()) :: {:ok, struct()} | {:error, :not_found}
  @callback invoice_lines(Ecto.UUID.t()) :: [map()]
  @callback member_shop_terms(Ecto.UUID.t()) ::
              %{membership_id: Ecto.UUID.t(), member_discount_percent: integer() | nil} | nil
  @callback update_invoice_params(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback update_invoice(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback mark_overdue_invoices() :: :ok | {:error, term()}
  @callback list_finance_cleanup_records(Palee.Finance.Domain.CleanupRecordFilter.t()) ::
              %{records: [map()], next_cursor: String.t() | nil}
  @callback get_finance_cleanup_record(String.t(), String.t()) :: map() | nil
  @callback list_finance_customer_ids() :: [Ecto.UUID.t()]
  @callback soft_delete_finance_record(String.t(), Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback create_invoice(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback generate_renewal_invoice(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback issue_invoice(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback void_invoice(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback apply_credit_to_invoice(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback get_entitlement(Ecto.UUID.t()) :: map() | nil
  @callback get_effective_entitlement(Ecto.UUID.t()) :: map() | nil
  @callback package_coverage(Ecto.UUID.t(), [map()]) :: [boolean()]
  @callback reserve_entitlement(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback check_entitlements(Ecto.UUID.t(), [map()]) :: [:ok | {:error, atom()}]
  @callback finalize_entitlement(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback release_entitlement(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback grant_allowance(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback revoke_allowance_grant(Ecto.UUID.t(), Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback release_stale_entitlement_reservations(DateTime.t()) ::
              {:ok, non_neg_integer()} | {:error, term()}
  @callback transition_entitlement_source(
              Ecto.UUID.t(),
              String.t(),
              Ecto.UUID.t(),
              atom(),
              :finalize | :release | :reopen,
              map()
            ) :: {:ok, map()} | {:error, term()}
  @doc """
  ADR-805: gives back what a source already used. Finds the finalized
  entries (`event_type: "finalize"`) of `allowance` written with `source_id`
  for the user, reopens each and releases its reservation.
  """
  @callback return_finalized_entitlement(
              Ecto.UUID.t(),
              String.t(),
              Ecto.UUID.t(),
              atom(),
              map()
            ) :: {:ok, non_neg_integer()} | {:error, term()}
  @callback list_expiring_memberships(non_neg_integer()) :: [map()]
  @doc "ADR-252: people whose subscription to `package_id` covers `date`."
  @callback package_holder_user_ids(Ecto.UUID.t(), Date.t()) :: [Ecto.UUID.t()]
  @callback operational_queues(map()) :: map()
  @callback financial_summary(map()) :: map()
  @callback package_location_scopes() :: %{optional(String.t()) => :all | [String.t()]}
  @callback create_promotion_campaign(map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback list_promotion_campaigns() :: [map()]
  @callback create_promotion_code(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback list_promotion_codes(Ecto.UUID.t() | nil) :: [map()]
  @doc "Active campaigns flagged `params.member_visible`, with their active codes (two reads)."
  @callback list_member_visible_promotions() :: {campaigns :: [map()], codes :: [map()]}
  @callback redeem_promotion(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback create_referral_program(map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback update_referral_program(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback list_referral_programs() :: [map()]
  @callback get_active_referral_program() :: map() | nil
  @callback get_referral_program(Ecto.UUID.t()) :: map() | nil
  @doc "ADR-156: a qualified invite opens a pending referral under its own programme."
  @callback open_attributed_referral(map()) :: {:ok, map()} | {:error, term()}
  @callback count_referral_events_since(Ecto.UUID.t(), DateTime.t()) :: non_neg_integer()
  @callback referral_outcomes([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => map()}
  @callback cancel_subscription(Ecto.UUID.t(), Ecto.UUID.t()) ::
              {:ok, map()} | {:error, term()}
  @doc "ADR-660: what removing a package would touch (its invoices and money)."
  @callback package_removal_preview(Ecto.UUID.t(), Ecto.UUID.t()) ::
              {:ok, map()} | {:error, term()}
  @doc """
  ADR-660: removes a package (`attrs`: `invoice_choice`, `may_write_off?`,
  `actor_id`, `actor_roles`, `reason`, `reason_shared`).
  """
  @callback remove_package(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @doc "ADR-660: undoes a removal while its undo is open."
  @callback undo_package_removal(Ecto.UUID.t(), Ecto.UUID.t(), Ecto.UUID.t()) ::
              {:ok, map()} | {:error, term()}
  @doc "ADR-660: `{:settle | :wait | :skip, removal}` for a removal at `now`."
  @callback settle_package_removal(Ecto.UUID.t(), DateTime.t()) ::
              {:ok, {:settle | :wait | :skip, map()}} | {:error, term()}
  @doc "ADR-660: removals whose undo closed before `now` that were never settled."
  @callback unsettled_package_removal_ids(DateTime.t()) :: [Ecto.UUID.t()]
  @doc "ADR-660: how many upcoming bookings the settled removal cancelled."
  @callback record_package_removal_bookings(Ecto.UUID.t(), non_neg_integer()) ::
              {:ok, map()} | {:error, term()}
  @callback extend_current_subscription(Ecto.UUID.t(), pos_integer()) ::
              {:ok, map()} | {:error, term()}
  @callback create_referral_event(map()) :: {:ok, map()} | {:error, term()}
  @callback update_referral_status(Ecto.UUID.t(), String.t()) :: {:ok, map()} | {:error, term()}
  @callback list_referral_events() :: [map()]
  @callback create_referral_reward(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback list_referral_rewards() :: [map()]
  @callback update_referral_reward_status(Ecto.UUID.t(), String.t()) ::
              {:ok, map()} | {:error, term()}
  @callback refresh_aggregates() :: :ok | {:error, term()}
  @callback get_finance_settings() :: map()
  @callback update_finance_settings(map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @doc "ADR-633: since when the box's clients book only with a package (nil: off)."
  @callback put_package_rule_since(DateTime.t() | nil) :: {:ok, map()} | {:error, term()}
  @callback membership_outstanding_balance_cents(Ecto.UUID.t()) :: non_neg_integer()
  @callback outstanding_balance_per_membership([Ecto.UUID.t()]) ::
              %{optional(Ecto.UUID.t()) => non_neg_integer()}
  @callback invoice_balance_due_map([Ecto.UUID.t()]) ::
              %{optional(Ecto.UUID.t()) => non_neg_integer()}
  @callback update_membership_reminder_timestamp(Ecto.UUID.t()) :: :ok
  @callback memberships_needing_payment_reminder(non_neg_integer()) :: [map()]
  @type subscription_notice ::
          :expiry_reminder | :end_day | :grace_notice | :renewal_followup
  @callback subscriptions_needing_expiry_notice(subscription_notice(), map()) :: [map()]
  @callback mark_subscription_notice_sent(Ecto.UUID.t(), subscription_notice()) :: :ok
  @doc "ADR-220: the member's (or staff's) renewal choice for one subscription."
  # ADR-248: withdrawal from a package bought online.
  @callback withdrawal_facts(payment_id :: Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  @callback withdraw_subscription(subscription_id :: Ecto.UUID.t(), Date.t()) ::
              {:ok, map()} | {:error, term()}
  @callback set_subscription_auto_renew(Ecto.UUID.t(), String.t(), boolean(), String.t()) ::
              {:ok, map()} | {:error, term()}
  @doc "ADR-220: the last day a member leaving today would keep, or nil without a membership."
  @callback membership_leave_preview(Ecto.UUID.t()) :: Date.t() | nil
  @doc "ADR-220: the member leaves the box (`by` member) or staff mark them as left."
  @callback leave_membership(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback undo_leave_membership(Ecto.UUID.t(), String.t()) :: {:ok, map()} | {:error, term()}
  @callback rejoin_after_leaving(Ecto.UUID.t()) :: {:ok, map() | nil} | {:error, term()}
  @doc "Refreshes every snapshot; returns the memberships that lost access."
  @callback refresh_entitlement_snapshots() :: [map()]
  @doc "ADR-871: the relation grants (`[:member | :athlete]`) of each package active today."
  @callback active_relation_grants(Ecto.UUID.t()) :: [[atom()]]
  @doc "ADR-871: whether the box in scope sells online programming."
  @callback offers_online_programming?() :: boolean()
  @doc "ADR-612: settles what is owed on an invoice with a non-cash forgiveness credit."
  @callback forgive_invoice(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @doc "ADR-612: works one membership's access and status out again now."
  @callback refresh_member_entitlement(Ecto.UUID.t()) :: :ok
  # ADR-274: subscription charges and values staff set by hand.
  @callback charge_due_subscriptions(Date.t()) :: [map()]
  @callback charge_subscription_now(Ecto.UUID.t()) :: {:ok, [map()]} | {:error, term()}
  @callback set_value_override(Ecto.UUID.t(), String.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback reset_value_override(Ecto.UUID.t(), String.t(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback list_value_overrides(Ecto.UUID.t()) :: [map()]
  @callback total_outstanding_balance_cents() :: non_neg_integer()
  @callback count_pending_referral_approvals() :: non_neg_integer()

  @callback create_freeze(binary(), binary() | nil, map()) :: {:ok, map()} | {:error, term()}
  @callback cancel_freeze(binary(), binary(), map()) :: {:ok, map()} | {:error, term()}
  @callback list_freezes(binary()) :: [map()]
  @callback booking_terms(binary(), Date.t()) :: map()
  @doc """
  ADR-341: money received and given back between two dates (inclusive),
  each with who it is attributed to: the package's personal-training coach
  (`pt_coach_id`) and the staff member who recorded it (`sold_by_id`).
  Card surcharges are left out (a card fee, not a sale).
  """
  @callback coach_sales(Date.t(), Date.t()) :: [map()]
  @doc "ADR-342: whether the person may take the package now (`:member` or `:staff`)."
  @callback purchase_eligibility(binary(), binary(), :member | :staff, Date.t()) ::
              :ok | {:error, atom()}
  @callback allowance_terms(binary(), atom(), Date.t()) :: map() | nil
  # ADR-098 payment models
  @callback list_beneficiaries(binary()) :: [map()]
  @callback add_beneficiary(binary(), binary(), binary(), map()) ::
              {:ok, map()} | {:error, term()}
  @callback remove_beneficiary(binary(), binary()) :: {:ok, map()} | {:error, term()}
  @callback list_corporate_clients() :: [map()]
  @callback get_corporate_client(binary()) :: map() | nil
  @callback find_corporate_client(map()) :: map() | nil
  @callback create_corporate_client(map()) :: {:ok, map()} | {:error, term()}
  @callback update_corporate_client(binary(), map()) :: {:ok, map()} | {:error, term()}
  @callback enroll_corporate_seat(binary(), binary(), map()) :: {:ok, map()} | {:error, term()}
  @callback end_corporate_seat(binary(), binary()) :: {:ok, map()} | {:error, term()}
  @callback list_corporate_seats(binary()) :: [map()]
  @callback end_email_domain_seats([binary()], String.t() | nil) ::
              {:ok, [map()]} | {:error, term()}
  @callback generate_corporate_invoice(binary(), Date.t()) :: {:ok, map()} | {:error, term()}
  @callback list_corporate_invoices(binary()) :: [map()]
  @callback set_corporate_invoice_status(binary(), String.t()) :: {:ok, map()} | {:error, term()}
  @callback get_corporate_invoice(String.t()) :: map() | nil
  @callback record_corporate_payment(String.t(), String.t() | nil, map()) ::
              {:ok, map()} | {:error, term()}
  @callback reverse_corporate_payment(String.t(), String.t(), String.t() | nil, map()) ::
              {:ok, map()} | {:error, term()}
  @callback issue_due_corporate_invoices(Date.t()) :: [map()]
  @callback mark_overdue_corporate_invoices(Date.t()) :: non_neg_integer()
  @callback corporate_invoices_needing_reminder(Date.t(), pos_integer()) :: [map()]
  @callback mark_corporate_invoice_reminded(String.t(), Date.t()) ::
              {:ok, map()} | {:error, term()}
  @callback subscriptions_due_for_expiry_reminder(Date.t()) :: [map()]
end
