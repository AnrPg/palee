defmodule PaleeWeb.RouteUndo do
  @moduledoc """
  ADR-860: whether each kind of staff change (its «Αρχείο ενεργειών» key,
  `PaleeWeb.RouteActivity`) can be undone:

    * `:reversible`: its use case offers an undo (`Palee.Undo.offer/1`) and
      an area module of `Palee.Application.UndoOperations` lists it with its
      operations (this wins over every list below);
    * `:finance`: money (ANR: finance pages are out). The screens show
      «🔒 Αναίρεση» and explain where to correct it (pick 12);
    * `:never`: it reached people or other systems (a message sent, a door
      opened, a code rotated, an export) or is itself an undo;
    * `:pending`: not reversible yet; each waits for its inverse. This list
      is the backlog.

  `RouteUndoTest` fails on a key without a class, so a new staff change is
  always decided, and on a reversible key whose operations are unknown.
  """

  alias Palee.ActivityLog.Domain.Actions
  alias Palee.Application.UndoOperations

  @finance_areas ~w(money packages staff_pay)a

  # Finance-area keys that are reversible all the same, because they move no
  # money: the `package_audience.*` settings (who sees which package, the
  # featured package) change no charge, payment, receipt, holding, balance
  # or provider object and tell no one. `Palee.Application.Undo.FinanceSettings`
  # lists them; `class/1` checks reversible keys first. Every other key of the
  # money, packages and staff_pay areas stays `:finance` (reviewed one by one
  # for ANR on 2026-11-30: each moves money or changes what people pay, hold
  # or are paid).

  # Money outside the money areas: paid events, card surcharges, a box's
  # payment and fiscal connections, shop orders and desk sales (pick 13).
  @finance_keys ~w(
    card_surcharge.update event.mark_paid event.refund fiscal.connection_save
    fiscal.export_settings_save fiscal.identity_save fiscal.tax_rates_save
    payment_account.connect payment_account.disconnect payment_account.options
    payment_account.save programme.refund shop.desk_sale shop.order_cancel
    shop.order_fiscal_receipt shop.order_payment shop.order_pickup shop.order_ready
    shop.order_refund
  )

  # Settings (ADR-860):
  #   * integration.email_list_save syncs the members to the outside provider at once;
  #   * public_profile.photo_add is an upload step, not a change: the photo joins
  #     the page only with public_profile.update, whose undo covers it;
  #   * website.domain_add / domain_remove reach DNS, the Ingress and its
  #     certificate, and adding a host again draws a new verification token;
  #   * website.translations_machine reaches no one: it is a paid AI call, and an
  #     undo would throw away what was paid for.
  @never ~w(
    undo.undo undo.redo
    box_review.reply box_review.report box_screen.pairing_code business.activation_request
    check_in.door_rotate check_in.member_code_revoke check_in.nfc_rotate check_in.poster_rotate
    class_notice.send contact.consent data_export.create demo_data.remove demo_data.seed
    document.request door.token_rotate door.unlock email_sender.delete email_sender.save
    event.cohost_invite event.cohost_trial_offer event.message event.trial_offer
    follower_invite.send import.apply import.invite import.undo integration.delivery_replay
    integration.email_list_sync integration.key_create integration.key_revoke
    integration.key_rotate integration.unsubscribe_url_rotate integration.webhook_secret_rotate
    lead.import member.leave_undo message.cancel message.retry message.send metric.reset_undo
    organization.archive organization.transfer website.domain_instructions
    integration.email_list_save public_profile.photo_add website.domain_add
    website.domain_remove website.translations_machine
  )

  # Places and equipment: gone for good. A removed room photo or cleaning
  # point deletes its image; a removed door's controller secrets and event
  # URL are not kept; a removed box screen is cut off from its TV, which
  # must be paired again.
  @never @never ++
           ~w(space.photo_delete space.cleaning_point_delete door.delete box_screen.delete)

  # People (ADR-860): imports keep their own 7-day undo on the import page;
  # a lead's erasure was the person's request to be forgotten; an opt-out is
  # the person's own no to marketing, which staff never take back.
  @never @never ++ ~w(import.create import.delete lead.delete lead.opt_out)

  # Pending by case (ADR-860): member.role_change is reversible, but a role
  # change that adds or drops «Μέλος box» or «Αθλητής», or changes the role
  # the person buys as, offers no undo: leaving a client role cancels future
  # bookings (giving their visits back) and archives programmes, and the
  # buyer role rewrites the finance profile; setting the roles back would
  # bring none of that back.
  @pending ~w(
    appointment.attendance appointment.book appointment.cancel appointment.slot_cancel
    appointment.slot_create assigned_workout.create assigned_workout.delete
    assigned_workout.update booking.approve booking.reject challenge.create challenge.delete
    challenge.update class.booking_workout class.create class.day_workout_follow class.delete
    class.live_workout class.series_create class.state_change class.update class.workout_link
    class.workouts_set class_type.create class_type.delete class_type.update cleaning.finish
    cleaning.start club.archive club.create club.member_remove club.request_answer
    coaching_relationship.create coaching_relationship.end community.group_decide
    community.group_reopen community.report_act contact.delete
    day_workout.delete day_workout.set document.request_cancel
    document.requirement_set document.template_archive
    document.template_create document.template_publish event.attendee_remove event.cancel
    event.check_in event.cohost_answer event.cohost_remove event.create event.update
    form_review.complete health_certificate.add health_certificate.delete
    injury.create injury.heal injury.reopen injury.update injury_warning.acknowledge
    integration.email_list_delete integration.webhook_create integration.webhook_delete
    inventory.machine_event inventory.supply_low inventory.supply_movement join_request.accept
    join_request.decline lead.contacted lead.convert lead.create lead.move lead.note
    lead.task_add lead.task_done logo.remove logo.set
    member.class_placement member.guest_create
    member.leave_record member.programming member.remove
    member.risk_contacted member.status_reset
    member.status_set member.update metric.reset nutrition_plan.save perk.claim_revoke
    perk.claim_use perk.codes_add perk.create perk.delete perk.expire perk.pause perk.publish
    perk.update programme.archive programme.cover_remove programme.cover_set programme.create
    programme.publish programme.restore programme.review_moderate programme.update rank.award
    rank.revoke rank.skill_check rank.skills_batch rank_ladder.create rank_ladder.delete
    rank_ladder.update review.status scale_levels.update
    scaling_suggestion.approve scaling_suggestion.dismiss settings.recipe_apply
    shop.pricing_target shop.product_create shop.product_promote shop.product_status
    shop.product_update shop.promotion_code_update shop.stock_movement shop.variant_archive
    shop.variant_create shop.variant_update training_goal.set trial.accept trial.attendance
    trial.decline trial_policy.update video.archive video.create video.publish video.update
    website.publish website.translations_keep website.translations_save workout.copy
    workout.create workout.delete workout.duplicate workout.exercise_matches workout.goals_update
    workout.publish workout.reopen workout.update workout_folder.create workout_folder.delete
    workout_folder.update workout_type.create workout_type.merge workout_type.update
  )

  @type class :: :reversible | :finance | :never | :pending | :unclassified

  @spec class(String.t() | nil) :: class()
  def class(nil), do: :unclassified

  def class(key) when is_binary(key) do
    cond do
      is_map_key(UndoOperations.reversible_keys(), key) -> :reversible
      key in @finance_keys or Actions.area(key) in @finance_areas -> :finance
      key in @never -> :never
      key in @pending -> :pending
      true -> :unclassified
    end
  end

  @doc "The operations a reversible key's offers use."
  def operations(key), do: Map.get(UndoOperations.reversible_keys(), key, [])

  def reversible_keys, do: UndoOperations.reversible_keys() |> Map.keys() |> Enum.sort()
  def never_keys, do: @never
  def pending_keys, do: @pending
  def finance_keys, do: @finance_keys
end
