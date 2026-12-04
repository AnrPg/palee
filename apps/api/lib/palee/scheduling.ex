defmodule Palee.Scheduling do
  alias Palee.Scheduling.Commands.{
    ApproveBooking,
    AttachTimeoutJob,
    CancelUserBookingsForRoleTransition,
    CreateClassType,
    CreateClassSeries,
    DeleteClassSeriesForWorkout,
    ExtendClassSeries,
    CreateSlot,
    DeleteSlotsForWorkout,
    DeleteSlot,
    RecordAttendance,
    RejectBooking,
    ResolveBookingOperation,
    SubmitBooking,
    SubmitAutoApprovedBooking,
    TimeoutBooking,
    ArchiveClassType,
    UpdateClassType,
    UpdateSlot,
    WithdrawBooking
  }

  alias Palee.Scheduling.Queries.{
    GetBooking,
    GetBookingByClientOperation,
    GetCalendarWeek,
    GetAttendance,
    GetApprovedBookingForClass,
    GetClassType,
    ListClassTypes,
    ListWorkoutChangeTargets,
    GetPendingBookings,
    GetSlot
  }

  defdelegate transaction(context, fun), to: Palee.Scheduling.SchedulingStore

  # ADR-359 (CP-E1): «Πρώτη επίσκεψη», «Επισκέπτης» and the other visit badges.
  defdelegate visit_badges(facts), to: Palee.Scheduling.Domain.VisitBadges, as: :badges

  # ADR-357 (CP-D3): «Χωρίς WOD» / «Μικτό» / «Όλα με WOD» per gym day.
  defdelegate day_assignment_tags(dates, classes),
    to: Palee.Scheduling.Domain.DayAssignmentTag,
    as: :by_day

  @doc "ADR-342: start times of the member's live bookings from `from` on."
  defdelegate member_booking_times(context, user_id, from), to: Palee.Scheduling.SchedulingStore

  @doc "ADR-920: records who held a place when the box cancelled a class."
  defdelegate record_class_cancel_releases(context, slot_id, user_ids),
    to: Palee.Scheduling.SchedulingStore

  @doc "ADR-1040: who holds an approved place in one class (`@class`)."
  defdelegate class_booked_user_ids(context, slot_id), to: Palee.Scheduling.SchedulingStore

  @doc "ADR-920: of `slot_ids`, the cancelled classes that released this person's place."
  defdelegate class_cancel_releases(context, user_id, slot_ids),
    to: Palee.Scheduling.SchedulingStore

  @doc "ADR-920: the classes a member holds or held a place in, with their WODs and facts."
  defdelegate member_wod_classes(context, user_id, workout_id \\ nil),
    to: Palee.Scheduling.SchedulingStore

  @doc "ADR-920: the classes that use a WOD, newest first."
  defdelegate workout_class_slots(context, workout_id, limit),
    to: Palee.Scheduling.SchedulingStore

  @doc "ADR-341: classes held in `[from, to)` with coach and attendance counts."
  defdelegate coach_classes(context, from, to), to: Palee.Scheduling.SchedulingStore

  @doc "The class levels a class type can have (ADR-197 reads them for Γύρω μου)."
  defdelegate class_levels(), to: Palee.Scheduling.ClassType, as: :levels
  defdelegate create_slot(context, params), to: CreateSlot, as: :call
  defdelegate create_slot(params), to: CreateSlot, as: :call
  defdelegate create_class_series(context, params), to: CreateClassSeries, as: :call
  defdelegate create_class_series(params), to: CreateClassSeries, as: :call
  defdelegate extend_class_series(context, series_id, horizon), to: ExtendClassSeries, as: :call

  # ADR-200: an edit to one class of a series, applied further.
  def get_class_series(%{organization_id: _} = context, id),
    do: Palee.Scheduling.SchedulingStore.get_class_series(context, id)

  def list_series_slots(%{organization_id: _} = context, series_id, %DateTime{} = after_at),
    do: Palee.Scheduling.SchedulingStore.list_series_slots(context, series_id, after_at)

  def update_class_series(%{organization_id: _} = context, id, params),
    do: Palee.Scheduling.SchedulingStore.update_class_series(context, id, params)

  def set_slot_state(%{organization_id: _} = context, id, params),
    do: Palee.Scheduling.SchedulingStore.set_slot_state(context, id, params)

  # ADR-138 D7: class-slot groups.
  def list_active_class_series(%{organization_id: _} = context),
    do: Palee.Scheduling.SchedulingStore.list_active_class_series(context)

  def series_booking_counts(%{organization_id: _} = context, %DateTime{} = since),
    do: Palee.Scheduling.SchedulingStore.series_booking_counts(context, since)

  defdelegate extend_class_series(series_id, horizon), to: ExtendClassSeries, as: :call
  defdelegate update_slot(context, id, params), to: UpdateSlot, as: :call
  defdelegate update_slot(id, params), to: UpdateSlot, as: :call
  defdelegate delete_slot(context, id), to: DeleteSlot, as: :call
  defdelegate delete_slot(id), to: DeleteSlot, as: :call
  defdelegate delete_slots_for_workout(context, workout_id), to: DeleteSlotsForWorkout, as: :call
  defdelegate delete_slots_for_workout(workout_id), to: DeleteSlotsForWorkout, as: :call

  defdelegate delete_class_series_for_workout(context, workout_id),
    to: DeleteClassSeriesForWorkout,
    as: :call

  defdelegate delete_class_series_for_workout(workout_id),
    to: DeleteClassSeriesForWorkout,
    as: :call

  defdelegate create_class_type(context, params), to: CreateClassType, as: :call
  defdelegate create_class_type(params), to: CreateClassType, as: :call
  defdelegate update_class_type(context, id, params), to: UpdateClassType, as: :call
  defdelegate update_class_type(id, params), to: UpdateClassType, as: :call
  defdelegate archive_class_type(context, id, replacement_id), to: ArchiveClassType, as: :call
  defdelegate archive_class_type(id, replacement_id), to: ArchiveClassType, as: :call

  @doc "ADR-860: an archived class type in use again (the undo of its archive)."
  def restore_class_type(%{organization_id: _} = context, id),
    do: Palee.Scheduling.SchedulingStore.restore_class_type(context, id)

  defdelegate list_class_types(context, opts), to: ListClassTypes, as: :call
  defdelegate list_class_types(context), to: ListClassTypes, as: :call
  defdelegate list_class_types(), to: ListClassTypes, as: :call
  defdelegate get_class_type(context, id, opts), to: GetClassType, as: :call
  defdelegate get_class_type(context, id), to: GetClassType, as: :call
  defdelegate get_class_type(id), to: GetClassType, as: :call

  defdelegate list_workout_change_targets(context, workout_id),
    to: ListWorkoutChangeTargets,
    as: :for_workout

  defdelegate list_workout_change_targets(workout_id),
    to: ListWorkoutChangeTargets,
    as: :for_workout

  defdelegate list_slot_ids_for_workout(context, workout_id),
    to: ListWorkoutChangeTargets,
    as: :slot_ids_for_workout

  defdelegate list_slot_ids_for_workout(workout_id),
    to: ListWorkoutChangeTargets,
    as: :slot_ids_for_workout

  defdelegate get_slot(context, id), to: GetSlot, as: :call
  defdelegate get_slot(id), to: GetSlot, as: :call
  defdelegate get_booking(context, id), to: GetBooking, as: :call
  defdelegate get_booking(id), to: GetBooking, as: :call

  @doc "Past approved bookings of a user, newest first, with class, workout and attendance."
  def list_class_history(context, user_id, opts),
    do: Palee.Scheduling.SchedulingStore.list_class_history(context, user_id, opts)

  @doc "Classes attended per person since each one's date, in one query (ADR-400 follow-up)."
  def count_attended_since(_context, since_by_user, _class_type_ids)
      when map_size(since_by_user) == 0,
      do: %{}

  def count_attended_since(context, since_by_user, class_type_ids),
    do:
      Palee.Scheduling.SchedulingStore.count_attended_since(
        context,
        since_by_user,
        class_type_ids
      )

  def get_booking_execution_access(context, booking_id, user_id),
    do:
      Palee.Scheduling.SchedulingStore.get_booking_execution_access(
        context,
        booking_id,
        user_id
      )

  def get_booking_execution_access(booking_id, user_id),
    do:
      Palee.Scheduling.SchedulingStore.get_booking_execution_access(
        booking_id,
        user_id
      )

  defdelegate record_attendance(context, params), to: RecordAttendance, as: :call
  defdelegate record_attendance(params), to: RecordAttendance, as: :call

  @doc "The member's attendance status per class, for the classes given."
  def list_user_attendance(%{organization_id: _} = context, user_id, slot_ids),
    do: Palee.Scheduling.SchedulingStore.list_user_attendance(context, user_id, slot_ids)

  @doc "When the person last came to a class of the box (attended), nil if never."
  def last_attended_at(%{organization_id: _} = context, user_id),
    do: Palee.Scheduling.SchedulingStore.last_attended_at(context, user_id)

  @doc """
  ADR-198: everyone's attendance on the classes given, keyed by
  `{slot_id, user_id}`, for the staff roster (the coach's check-in desk).
  """
  def list_class_attendance(%{organization_id: _} = context, slot_ids),
    do: Palee.Scheduling.SchedulingStore.list_class_attendance(context, slot_ids)

  @doc """
  ADR-850: the roster's marks with who made them: `%{status, source,
  marked_at}` by `{slot_id, user_id}`; `source` is `"self"` for the member's
  own check-in, `"scan"` for a door scan, else `"staff"`.
  """
  def list_class_attendance_marks(%{organization_id: _} = context, slot_ids),
    do: Palee.Scheduling.SchedulingStore.list_class_attendance_marks(context, slot_ids)

  @doc "ADR-155: one attendance record by id (undoing a scan)."
  def get_attendance(%{organization_id: _} = context, id),
    do: Palee.Scheduling.SchedulingStore.get_attendance(context, id)

  @doc "ADR-155: class check-ins (with a method) since `since`, at a location or anywhere."
  def list_recent_class_check_ins(%{organization_id: _} = context, since, location_id \\ nil),
    do:
      Palee.Scheduling.SchedulingStore.list_recent_class_check_ins(
        context,
        since,
        location_id
      )

  @doc "ADR-155: removes an attendance record (undoing a scan within its minute)."
  def delete_attendance(%{organization_id: _} = context, id),
    do: Palee.Scheduling.SchedulingStore.delete_attendance(context, id)

  defdelegate self_check_in_window(slot), to: Palee.Scheduling.Domain.AttendancePolicy

  defdelegate self_check_in(booking, slot, existing, now),
    to: Palee.Scheduling.Domain.AttendancePolicy

  defdelegate get_attendance_for_user_class(context, user_id, scheduled_class_id),
    to: GetAttendance,
    as: :for_user_class

  defdelegate get_attendance_for_user_class(user_id, scheduled_class_id),
    to: GetAttendance,
    as: :for_user_class

  defdelegate get_approved_booking_for_class(context, user_id, scheduled_class_id),
    to: GetApprovedBookingForClass,
    as: :call

  defdelegate get_approved_booking_for_class(user_id, scheduled_class_id),
    to: GetApprovedBookingForClass,
    as: :call

  @doc "ADR-795: classes the member completed from `from` on (the first one starts a waiting package)."
  def completed_member_classes(
        context,
        user_id,
        %DateTime{} = from,
        %DateTime{} = now \\ DateTime.utc_now()
      ),
      do: Palee.Scheduling.SchedulingStore.completed_member_classes(context, user_id, from, now)

  defdelegate get_calendar_week(context, params), to: GetCalendarWeek, as: :call
  defdelegate get_calendar_week(params), to: GetCalendarWeek, as: :call
  defdelegate get_pending_bookings(context), to: GetPendingBookings, as: :call
  defdelegate get_pending_bookings(), to: GetPendingBookings, as: :call

  defdelegate submit_booking(context, user_id, slot_id, timeout_minutes),
    to: SubmitBooking,
    as: :call

  defdelegate submit_booking(user_id, slot_id, timeout_minutes), to: SubmitBooking, as: :call

  @doc "ADR-120: `opts` may carry `client_operation_id:` for replay dedupe."
  defdelegate submit_booking(context, user_id, slot_id, timeout_minutes, opts),
    to: SubmitBooking,
    as: :call

  defdelegate submit_auto_approved_booking(context, user_id, slot_id),
    to: SubmitAutoApprovedBooking,
    as: :call

  defdelegate submit_auto_approved_booking(context, user_id, slot_id, opts),
    to: SubmitAutoApprovedBooking,
    as: :call

  defdelegate get_booking_by_client_operation(context, user_id, client_operation_id),
    to: GetBookingByClientOperation,
    as: :call

  @doc """
  ADR-120 idempotent admin resolution. `params` holds `:status`
  (`:approved | :rejected`), `:admin_message`, and `:resolution_operation_id`.
  Returns `{:ok, booking, :resolved | :replayed}`.
  """
  defdelegate resolve_booking_operation(context, id, params, reconciliation),
    to: ResolveBookingOperation,
    as: :call

  defdelegate submit_auto_approved_booking(user_id, slot_id),
    to: SubmitAutoApprovedBooking,
    as: :call

  defdelegate approve_booking(context, id, admin_message), to: ApproveBooking, as: :call
  defdelegate approve_booking(id, admin_message), to: ApproveBooking, as: :call

  def reject_booking(%{organization_id: _} = context, id, admin_message),
    do: RejectBooking.call(context, id, admin_message)

  defdelegate reject_booking(id, admin_message), to: RejectBooking, as: :call

  defdelegate reject_booking(context, id, admin_message, reconciliation),
    to: RejectBooking,
    as: :call

  defdelegate reject_booking(id, admin_message, reconciliation), to: RejectBooking, as: :call
  defdelegate attach_timeout_job(context, booking_id, job_id), to: AttachTimeoutJob, as: :call
  defdelegate attach_timeout_job(booking_id, job_id), to: AttachTimeoutJob, as: :call
  defdelegate timeout_booking(context, booking_id), to: TimeoutBooking, as: :call
  defdelegate timeout_booking(booking_id), to: TimeoutBooking, as: :call

  def withdraw_booking(%{organization_id: _} = context, id),
    do: WithdrawBooking.call(context, id)

  defdelegate withdraw_booking(context, id, reconciliation), to: WithdrawBooking, as: :call

  defdelegate cancel_active_future_bookings_for_user(context, user_id),
    to: CancelUserBookingsForRoleTransition,
    as: :call

  defdelegate cancel_active_future_bookings_for_user(user_id),
    to: CancelUserBookingsForRoleTransition,
    as: :call

  @doc "ADR-660: how many upcoming class bookings the person holds at the box."
  def count_active_future_bookings_for_user(%{organization_id: _} = context, user_id),
    do: Palee.Scheduling.SchedulingStore.count_active_future_bookings_for_user(context, user_id)

  @doc "ADR-746: replaces a class's WODs (ordered; the first is the class's WOD)."
  def set_class_workouts(context, slot_id, workout_ids),
    do: Palee.Scheduling.SchedulingStore.set_class_workouts(context, slot_id, workout_ids)

  @doc "ADR-746: the class's «Τώρα» (nil = its first WOD)."
  def set_live_workout(context, slot_id, workout_id),
    do: Palee.Scheduling.SchedulingStore.set_live_workout(context, slot_id, workout_id)

  @doc "ADR-746: the WOD a booking's person does (nil = «Θα αποφασίσω στο box»)."
  def choose_booking_workout(context, booking_id, workout_id, chosen_by_id, at),
    do:
      Palee.Scheduling.SchedulingStore.choose_booking_workout(
        context,
        booking_id,
        workout_id,
        chosen_by_id,
        at
      )

  def substitute_slot_workout(context, slot_id, new_workout_id),
    do:
      Palee.Scheduling.SchedulingStore.substitute_slot_workout(
        context,
        slot_id,
        new_workout_id
      )

  def substitute_slot_workout(slot_id, new_workout_id),
    do: Palee.Scheduling.SchedulingStore.substitute_slot_workout(slot_id, new_workout_id)

  def count_classes_today(context),
    do: Palee.Scheduling.SchedulingStore.count_classes_today(context)

  def count_classes_today,
    do: Palee.Scheduling.SchedulingStore.count_classes_today()

  def list_member_slots(context, user_id, start_at, end_at),
    do:
      Palee.Scheduling.SchedulingStore.list_member_slots(
        context,
        user_id,
        start_at,
        end_at
      )

  def list_member_slots(user_id, start_at, end_at),
    do: Palee.Scheduling.SchedulingStore.list_member_slots(user_id, start_at, end_at)

  @doc "WODs classes in [from, to) use, most recently scheduled first."
  def class_workout_usage(%{organization_id: _} = context, from, to, opts \\ []),
    do: Palee.Scheduling.SchedulingStore.class_workout_usage(context, from, to, opts)

  @doc "ADR-176: classes still without a WOD that start in [from, to)."
  def list_slots_missing_workout(%{organization_id: _} = context, from, to),
    do: Palee.Scheduling.SchedulingStore.list_slots_missing_workout(context, from, to)

  @doc "ADR-850: approved member seats of classes starting or ending in `(from, to]`."
  def list_class_seats(%{organization_id: _} = context, edge, from, to),
    do: Palee.Scheduling.SchedulingStore.list_class_seats(context, edge, from, to)

  defdelegate class_published?(slot),
    to: Palee.Scheduling.Domain.ClassWorkoutReadiness,
    as: :published?

  defdelegate class_workout_status(slot, now, zone),
    to: Palee.Scheduling.Domain.ClassWorkoutReadiness,
    as: :workout_status

  defdelegate class_workout_source(slot),
    to: Palee.Scheduling.Domain.DayWorkoutInheritance,
    as: :source

  defdelegate class_workout_alert_due(slot, now, zone),
    to: Palee.Scheduling.Domain.ClassWorkoutReadiness,
    as: :alert_due

  def class_workout_alert_horizon_hours,
    do: Palee.Scheduling.Domain.ClassWorkoutReadiness.alert_horizon_hours()

  @doc "Classes of the box in scope among `ids` (any order; missing ids are skipped)."
  def list_slots_by_ids(%{organization_id: _} = context, ids),
    do: Palee.Scheduling.SchedulingStore.list_slots_by_ids(context, ids)

  def get_settings(context), do: Palee.Scheduling.SchedulingStore.get_settings(context)
  def get_settings, do: Palee.Scheduling.SchedulingStore.get_settings()

  def update_settings(context, params),
    do: Palee.Scheduling.SchedulingStore.update_settings(context, params)

  def update_settings(params),
    do: Palee.Scheduling.SchedulingStore.update_settings(params)

  # Phase B (ADR-097): bookings that carry guest and allowance attributes, and waitlists.
  alias Palee.Scheduling.SchedulingStore

  def submit_booking_with(context, user_id, slot_id, timeout_minutes, attrs),
    do: SchedulingStore.create_booking_with(context, user_id, slot_id, timeout_minutes, attrs)

  def submit_auto_approved_booking_with(context, user_id, slot_id, attrs),
    do: SchedulingStore.create_approved_booking_with(context, user_id, slot_id, attrs)

  def join_waitlist(context, user_id, slot_id, attrs),
    do: SchedulingStore.create_waitlisted_booking(context, user_id, slot_id, attrs)

  def list_waitlist(context, slot_id), do: SchedulingStore.list_waitlist(context, slot_id)

  def promote_waitlisted_booking(context, booking_id),
    do: SchedulingStore.promote_waitlisted_booking(context, booking_id)

  # ADR-117 reviewed tenant export/purge. This context owns its table list and
  # retention policy; the shared executor only runs what this policy declares,
  # always inside a RepoContext session for the purge's tenant.
  def tenant_data_policy, do: Palee.Scheduling.Domain.TenantDataPolicy.policy()

  def tenant_data_inventory(context),
    do: Palee.TenantData.TableStore.inventory(tenant_data_policy(), context)

  def export_tenant_data(context, mode \\ :full),
    do: Palee.TenantData.TableStore.export(tenant_data_policy(), context, mode)

  def purge_tenant_data(context),
    do: Palee.TenantData.TableStore.purge(tenant_data_policy(), context)
end
