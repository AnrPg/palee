# ADR-1011: Discreet mode reaches people search, long leaderboards and the followers count
Date: 2026-12-04
Status: Accepted

## Context
ADR-1010 stopped the club «Μέλη» list from giving away a box's size while the
box hides it (ADR-890 `show_member_count`, «discreet mode»). The same audit
found three more ways to count a box's clients; ANR approved fixing all three
(2026-12-04), the third as a separate setting.

1. **People search inside a box** (`GET /api/me/search/users`, used by
   Messages, in-app sharing and PR sharing): any member got up to 20 of the
   box's people per query, an empty query too, so trying letters listed the
   whole box. It ignored the «keep me off member lists» choice and sent each
   person's role.
2. **WOD leaderboard over «Έτος»/«Όλα»**: up to 200 rows, a `total`, and an
   exact «top X%» next to a rank (rank 140, top 18% → about 780 people). Over
   a long window that is most of the box.
3. **Followers count** on the public box page (`followers_count`): always
   public, and many members follow their box.

## Decision
1. **`SearchUsers.call/2`** picks a policy:
   - staff of the box (any staff role, ADR-997): unchanged, roles included;
   - everyone else: people hidden from member lists never come back and
     `role` is null; and while the count is hidden, an empty query lists only
     people they follow, a query needs 3 characters and answers at most 8.
   Contract: `role` nullable. Web shows a role only when it gets one.
2. **`Gamification.Domain.DiscreetLeaderboard`** (pure): a box board over
   `year`/`all`, count hidden, reader not staff → the first 20 places plus the
   reader, `total: null`, no `percentile`, `top_percent` rounded up to
   1/5/10/25/50 and null past 50. `GetWorkoutLeaderboard` applies it and says
   `discreet: true`; the web then does not call a missing share «too few
   results». Shorter windows (one WOD in a day/week/month) are a chosen subset
   and stay as they were.
3. **`organization_settings.show_follower_count`** (nullable boolean, migration
   `20271204163000`): null follows `show_member_count`, so a discreet box hides
   its followers too until it chooses otherwise. `palee_follower_count_shown_ids/1`
   (SECURITY DEFINER) answers which businesses show it; `PublicBox` sends
   `followers_count: null` otherwise. Staff see their followers in «Πρόσκληση
   ακολούθων» either way. Settings API: `public_page.show_follower_count`
   (effective value on read, explicit on write; the store port became
   `put_public_page_settings/2`). Web: a second switch «Εμφάνιση αριθμού
   ακολούθων» under «Δημόσια σελίδα» (12 locales); both hints now say that a
   discreet box's members see only people they follow.

## Consequences
- With discreet mode on (the default) no member-facing answer lets a member
  count the box: club lists (ADR-1010), search, long leaderboards, followers.
- Existing boxes that never touched the setting hide their followers count
  from now on (it follows their hidden member count).
- New answers that list a business's people must check
  `Organizations.member_count_shown?/1` and staff before listing everyone.

## Implementation Notes
Tests: `show_member_count_test.exs` (search policy, followers switch),
`training_floor_controller_test.exs` (discreet board), `discreet_leaderboard_test.exs`,
`social_controller_test.exs`, web `MemberCountSetting.test.tsx`, `WodLeaderboard.test.tsx`.
