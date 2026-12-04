# ADR-1030: Password reset requests are archived, taken over at once, and an unconfirmed email gets the link too
Date: 2026-12-04
Status: Accepted

## Context
ADR-187 and ADR-206 left four gaps that ANR raised on 2026-12-04:

1. «Hide» took a request out of a handler's list with no way back, and
   closed requests (completed, rejected, dismissed) were deleted, so the
   vendor's log could not open them.
2. A person whose email was never confirmed got no email at all, only a
   handler request.
3. A request held by someone else said only «X is handling it»: not what X
   did, nor what a new link would do to theirs.
4. Only the vendor could take a held request, and only through «open»;
   everyone else waited 30 minutes for the claim to lapse or for the link
   to expire.

## Decision
### 1. Archive, never delete
- `password_reset_request_hides` becomes `password_reset_request_archives`
  (per handler; `archived_at`). Archiving only leaves the viewer's own list.
  `GET /api/password-resets` answers `{requests, archived}`; the web shows
  «N archived requests» under the list (`?view=archived`) with «Reopen».
- Requests are no longer deleted. Closing sets `closed_at`,
  `closed_outcome` (`completed | rejected | dismissed`), `closed_by_user_id`
  and clears the link hash, so the link stops working. Only one request per
  login is open at a time (partial unique index
  `password_reset_requests_open_login_id_index WHERE closed_at IS NULL`).
  Rows go with the login (cascade), as before.
- `GET /api/password-resets/:id` opens any request the viewer can handle:
  open, archived or closed (state `closed`). The vendor also gets `history`,
  the request's log lines.
- `POST /:id/reopen`: an archived request comes back to the viewer's list; a
  rejected or dismissed one opens again as new and unclaimed (409
  `already_open` if the person filed a newer one); a completed one never
  reopens (409 `cannot_reopen`).
- Every log line carries `request_id` (old lines backfilled where the
  request still existed). The log page links each such line to the request
  (`/password-resets?request=<id>&from=log`). New events: `archived`,
  `reopened`, `taken_over`, `link_emailed_unverified`.

### 2. Unconfirmed email
An email the person gave but never confirmed gets the one-hour emailed link
of ADR-206 (same limits, same `target_email` check), and the handler request
is filed as well (additive). The request stores `unverified_email` and
`unverified_email_link_at`; the web shows a chip plus a sentence saying
where the link went and what the handler can do. Using the link marks the
address as confirmed and closes the request as completed. Over the email
limits, only the handlers hear. «I can't access my email» still goes to the
handlers only.

Risk accepted by ANR: an address typed wrong at sign-up belongs to someone
else, who would get a working link. The link still needs the account's
email to be unchanged, lasts one hour, and the reset signs every device out
and notifies the person.

### 3. What the holder did (`handling`)
Each request carries `handling: {stage, by, at, previous, link_issued_by,
link_expires_at}` with `stage`:
- `opened`: holds it, no link yet;
- `link_sent`: sent the first link;
- `link_regenerated`: sent a link that replaced an earlier one
  (`link_issue_count > 1`, `previous_link_issued_by_user_id`);
- `taken_over`: took it from `previous` and has not sent a link since.
The web turns it into full sentences (`handling-notice.ts`), speaking to
the viewer when the replaced link or the replaced handler was theirs.

### 4. Take over at once
`POST /api/password-resets/:id/take-over {expected_holder_id?}`, open to
every handler of the request (not only the vendor):
- The request row is locked (`FOR UPDATE`) while the holder changes, so two
  take-overs never both win.
- `expected_holder_id` is the holder the viewer saw; if it changed since,
  nothing happens and the answer is 409 `holder_changed`, so nobody takes a
  request from someone they never saw.
- No idle window and no waiting for the link to expire. A link already out
  keeps working until the new holder sends another, which cancels it.
- The previous holder's next action (link, reject, dismiss, release) is
  refused with 409 `claimed_by_other`; their screen re-reads every 30 s and
  shows who took it.
- Opening («claim») never takes a held request any more, for the vendor
  too: taking over is always the explicit button.
- Logged as `taken_over` with `previous_handler_user_id/handle`.

## Consequences
- Pure rules live in `Identity.Domain.PasswordResetPolicy`
  (`held_by_other?`, `can_take_over?`, `take_over_changes`,
  `issue_changes`, `close_changes`, `can_reopen_closed?`,
  `handling_stage`); the store port gains `archive/2`, `unarchive/2`,
  `request_log/1` and loses `delete_request/1`, `hide/2`.
- Migration `20271204150000_password_reset_archive_takeover`.
- Closed requests are kept for the log; a retention window can be added
  later without changing the API.
