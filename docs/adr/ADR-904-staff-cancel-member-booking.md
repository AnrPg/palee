# ADR-904: Staff cancel a member's booking from the class page
Date: 2026-12-01
Status: Accepted

## Context
Members already withdraw their own booking (`DELETE /bookings/:id`,
`WithdrawBooking`): before the cancellation cutoff of their package (or the
box default) the visit goes back; past it, the withdrawal is a late
cancellation and the visit is used (ADR-097). Staff had no way to cancel a
member's seat from the class page: only reject a pending request, move the
member (ADR-225) or cancel the whole class.

ANR (2026-12-01): staff see «Ακύρωση» for each person in the class's side
panel. It works for the member, never charges the visit, and may override
the cutoff: past it, a popup says cancellations are not allowed that close
to the class and asks whether to override the rule; the override is
recorded as its own action.

## Decision
* One withdrawal for both: `StaffCancelBooking` (application) runs
  `WithdrawBooking.write/4` with `late_cancellation: false` and
  `WithdrawBooking.announce/5` as `:staff`. The visit is always released
  (a visit not yet used is simply not taken); the ledger reason says staff
  cancelled it, and «past the cancellation cutoff» when overridden.
* Admin adapter: `GET /admin/bookings/:id/cancellation` (the member's window:
  `late`, `cutoff_minutes`, `deadline`, from `WithdrawBooking.cancellation_window/2`,
  the same terms the member's cancel uses) and `DELETE /admin/bookings/:id`.
  Past the cutoff the delete answers 409 `cancellation_deadline_passed`
  with the window in `details`; staff then use `DELETE /admin/bookings/:id/override-deadline`
  (its own route, so the activity log key follows the route). The screen
  reads the window first, so it asks once; a cutoff that passes while the
  dialog is open turns the refusal into the override question.
* Who: `ClassPlacementAccess` (the same people who may put the member in the
  class: book_for_clients / manage_schedule at their branches, a coach in
  the classes they run). Route capabilities list all three.
* Activity log: `booking.cancel`, and `booking.cancel_deadline_override`
  (sensitive, so in the owner's daily summary) with the cutoff and deadline.
  Undo class `:never`: the member has been told and the seat may have gone
  to the waitlist; staff book again with «+ Προσθήκη».
* The member hears it: notification `booking_cancelled_by_staff` (category
  `bookings`), alongside the calendar-cancel email of ADR-392.
* Any withdrawal (member, staff, move) of a seat with recorded attendance
  (attended or no-show) is refused with `booking_has_attendance`: the visit
  is already settled by it, and the record would be left without its seat.
* Member side: the confirm says the visit will be charged when the free
  cancellation moment (`cancel_free_until`) has passed.

## Alternatives Considered
* Letting `DELETE /bookings/:id` act for staff too: it sits outside the staff
  pipeline (activity log, undo offers, route capabilities), so the override
  could not be recorded the same way. Both routes share the use case instead.
* Staff choosing whether a late cancel uses the visit: ANR chose «always
  back».

## Consequences
* The public API's `bookings.cancel` operation keeps its own path (an API key
  has no class-page staff member to authorise).
* Not built: staff removing someone from the waitlist on the class page
  (ADR-790 pick 2B kept the waitlist without a row menu); the endpoint
  already accepts a waitlist place.
