# ADR-1040: @mentions: tag people, boxes and groups in the texts people write
Date: 2026-12-04
Status: Accepted

## Context
Palee is about the social side of training (vision §4), but nobody could
point a text at someone: a thank-you to a training partner, a question to
the coaches, a heads-up to everyone in the 18:00 class. People wrote names
by hand, nobody was told, and the weekly theme «Η παρέα της προπόνησης» had
to be reworded because "tag them" was impossible (61491355).

ANR chose every option on the clickable mockup on 2026-12-04. The full list
of decisions, the plan and the build log are in
`docs/plans/2026-12-04-mentions-handoff.md`.

## Decision
### 1. Where tags work, and who hears
| Field | Kind | Told |
|---|---|---|
| Club post / comment | `club_post`, `club_comment` | push + card |
| Profile post / comment | `profile_post`, `profile_comment` | push + card |
| Event description | `event` | push + card (a weekly run once, from its first event) |
| Group chat (more than 2 people) | `group_message` | push + card |
| Staff note about a client | `staff_note` | staff only, push without the text |
| Bio | `bio` | nobody |
| Journal note | `journal_note` | nobody (the note stays private) |

`staff_message` is reserved for a staff-only chat that does not exist yet.

### 2. Storage: ids in the text, names when read
The text stores `@[u:<id>]`, `@[o:<id>]`, `@[all]`, `@[coaches]`,
`@[staff]`, `@[class:<id>]`, never a name. Every response that carries a
text also carries `mentions` (today's name, handle, avatar, link, `removed`),
so a rename shows everywhere at once. Pushes, emails, exports and previews
use `Mentions.plain_text/1`. The `mentions` table keeps one row per token
per text (author `user_id`, token `tag`), so edits notify only new people.

### 3. Who may tag whom
Anyone may tag anyone, except across a block (either way) and unless the
person's «Ποιος μπορεί να με κάνει tag» says otherwise (`everyone` default,
`following`, `nobody`). The database answers yes/no per person
(`palee_mention_admitting`); nobody's settings are read out. The tagged
person can remove the tag («Αφαίρεση tag»): the name stays as plain text,
the notification goes, and any guest access ends.

### 4. Boxes, coaches and group tags
- A box or independent coach with a published page can be tagged; readers
  get its page `/b/<slug>`. The tag tells the box's owners, admins and front
  desk (an independent coach is the owner of their business).
- Group tags are always written in English: `@all` (the club; a member
  group's members; the people going to an event; everyone else in a group
  chat), `@coaches`, `@staff` (staff notes only), `@class` (people booked
  in one class, shown as «@class 18:00» on the box's clock).
- `@all` in club posts and comments only by those who moderate the channel,
  in events by its managers, in group chats by anyone in it. One per text,
  3 per person per day, no push if the same person sent one in the last
  6 hours. `@class` by someone booked in that class, or the box's staff.

### 5. Outside a closed club: the guest view
A person tagged in a club post (or one of its comments) from outside the
club reads that one post and its comments for 30 days and can reply under
it, with the club's card (open events, «Γίνε μέλος», «Ακολούθησε»).
Private commenters show as «Μέλος του club». The guest is never a club
member: the post is read in its box's scope only after their own active
tag proves the grant. Club staff can turn this off per club
(`community_clubs.guest_mentions`); then outsiders cannot be tagged there.

### 6. Limits set by the Palee team
Tags per text (10), `@all` per person per day (3) and tag notifications per
person per hour (30, then collapsed) live in `mention_platform_settings`,
edited at `/platform/mention-limits` without a release.

### 7. Finding tagged posts
No new profile tab: the profile's Posts tab has the funnel «Όλα · Δικά μου ·
Με αναφέρουν». Other people see only posts they may already read.

## Rationale
- Ids in the text make renames, untagging and privacy checks cheap and
  safe; names are always today's.
- Asking the database only yes/no per person keeps settings and follows
  private while still enforcing them.
- The guest view lets a tag reach someone outside a closed club without
  giving them the club: the grant is the mention itself and ends with it.

## Alternatives Considered
- Storing `@handle`: breaks on rename and needs a lookup on every read.
- Only people who can already see the content can be tagged: ANR chose
  anyone (option C), with the guest view for closed clubs.
- A separate «Αναφορές» tab or notification switch: ANR chose the funnel
  filter and the existing social notification category.

## Consequences
- Every new text field must decide its `Source` row (notify mode, group
  tags, tenant or personal) before taking tags.
- New tables follow the tenancy rules: `mentions` is in `Tenancy.Audit`,
  `TenantDataPolicy` and the PersonalData catalog.
- Fields that take tags send `mentions` beside the text; clients must keep
  tolerating texts without it.

## Implementation Notes
- Hexagonal: `Palee.Mentions` (facade; pure `Token`, `Source`, `Policy`,
  `Diff`; port `MentionStore`), orchestrated by
  `Palee.Application.Mentions` (`prepare/5` before the write, `commit/3`
  after, `forget/3`, `untag/3`, `present/3`, `suggest/3`,
  `group_expander/2`, `class_rule/2`).
- Migrations `20271204170000_create_mentions` (the bio column grew to 900;
  the 150 limit counts a token as 12 characters) and
  `20271204190000_person_tagged_posts`.
- API: `GET /api/mentions/suggest`, `DELETE /api/mentions/:kind/:source_id`,
  `GET /api/me/community/posts/:id`, `GET /api/profile-posts/:id`,
  `PUT /api/org/:slug/community/clubs/:id/guest-mentions`,
  `GET /api/people/:id/posts?filter=`, `GET|PUT /api/platform/mention-limits`.
- Web: `MentionField` / `useMentionSuggestions` / `MentionText`,
  `PostFocus` (`?post=` and guest view).
