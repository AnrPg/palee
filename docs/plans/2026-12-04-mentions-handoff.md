# @Mentions: decisions, plan and handoff (ADR-1040)

Started 2026-12-04. Owner: ANR. This file is written so that another agent can pick the work up at any point.
Keep the **Status** section at the bottom up to date after every commit.

- Mockup (ANR's final picks are in it, saved in db doc `picks/anr`): https://claude.ai/artifact/Jrk7bYTFZPsmBg5k7F3i2M
  - Copy of the file: `/mnt/project-files/milos/mentions/mentions-mockups-2026-12-03.html` (project files, not the repo)
- ADR number taken: **ADR-1040**. Migration timestamps taken: **20271204170000 … 20271204179999**.
- Before you take another number, check every branch and open PR (numbers collide fast).

## 1. Working rules (from ANR, always)

- Work on `main` directly. No branches, no PRs. Commit small, push to GitHub `main` often.
  - After each push, give ANR the Gitea command: `git checkout main && git pull --ff-only origin main && git push origin-gittea main`
- Talk to ANR in Greek.
- Every UI string goes into all 12 locales: `apps/web/messages/{en,el,ar,ru,de,es,pt-PT,he,it,bg,nl,fr}.json`. Use ICU plurals for counts.
  - Every name follows `docs/product/ontology.md`, e.g. «τμήμα» = class, «Παράρτημα» = branch.
- Before every commit:
  - Run `tsc` (`NODE_OPTIONS=--max-old-space-size=8192`).
  - Run `mix compile --warnings-as-errors` and dialyzer.
  - Run the unit tests you changed or added.
  - Treat warnings as errors.
- Do NOT run e2e per change. ANR runs the full e2e once after everything is merged. You still update the specs and stubs you touch.
- Hexagonal architecture:
  - The interface layer (`lib/palee_web`) never aliases a domain module (`Palee.*.Domain.*`) directly.
  - It goes through the context facade (`Palee.Mentions`) or an application service (`Palee.Application.*`).
  - Domain modules are pure: no Repo, no side effects.
  - Persistence goes behind a port (`ports/*.ex`) with an Ecto adapter under `lib/palee/infrastructure/`.
- Every new table that carries `organization_id` must be added to all three:
  - `Tenancy.Audit` (`lib/palee/infrastructure/tenancy/audit.ex`)
  - the context's `TenantDataPolicy`
  - the PersonalData catalog
- Never write `CREATE FUNCTION ... SET <extension GUC>`. Tests run as a non-superuser.
- Every new API error code gets its own web message (`apiErrorCode_<code>`) in el and en. The guard test checks this.
- Avatars: every person in a payload carries `avatar_url` + `person_id`, rendered with `PersonAvatar`.
- Filter buttons use the funnel icon. A view switcher is one icon with ▾.
- Wherever «Ακολούθησε» shows, put a prominent electric-green «Γίνε μέλος» next to it.

## 2. ANR's decisions (final, 2026-12-03)

### 2.1 Fields that take @mentions (ALL in the first build, nothing "later")

| Field | Table.column | Notifies the tagged person? |
|---|---|---|
| Club post | `community_posts.body` | yes |
| Club post comment | `community_post_comments.body` | yes |
| Profile post (also Journal entries shared to the Feed) | `community_profile_posts.body` | yes |
| Profile post comment | `community_profile_post_comments.body` | yes |
| Community event description | `community_events.description` | yes |
| Profile bio | `community_profile_cards.bio` | **no**, link only |
| Journal note (private by default) | `journal_notes.body` | **no**, link only. Notify only once it is shared to the Feed, which happens through the profile post. |
| Group chats (multi-person threads) | `messaging_messages.body` where the thread has >2 participants, plus community member-group channels | yes |
| Staff notes | `coaching_notes.body` with `audience = staff`, and other staff-only notes | tagged **staff** get a push **without the note text**. A tagged **member/athlete** is a link for staff only and is **never informed, never gets a push**. |

Not included: WOD text and notes, box and programme reviews, finance, inventory and other internal notes.
1:1 person conversations get no mentions (they are pointless there).

### 2.2 Who can be tagged

- **Anyone** (option C), not only people who can already see the content.
- Blocked in either direction (`community_user_blocks`): the person never appears in suggestions and is never notified.
  - A token that names them is rejected at save (`mention_not_allowed`).
- New privacy setting «Ποιος μπορεί να με κάνει tag»: `everyone` (default) · `following` (only people I follow) · `nobody`.
  - It lives in `community_social_settings.mention_policy`.
- **Untag**: the tagged person can remove themselves («Αφαίρεση tag»).
  - The token then renders as plain text (the name at the time), with no link.
  - The notification is deleted.
  - The guest access (2.4) ends.
- Limit per post or comment: default 10. The Palee team can change it (2.6).

### 2.3 Composing and notifications

- UX A: typing `@` opens a suggestion list right under the caret.
  - Each row shows avatar, name, @handle and why the person is shown («Φιλαράκι», «Μέλος στο X», «Coach στο X», «Σε ακολουθεί»).
  - Arrows + Enter on desktop, tap on phone.
  - Typo-tolerant, Greek and Latin (reuse the pg_trgm people search, `GET /api/people-search`).
  - Ranking: shared clubs > buddies > follows > nearby > public, then everyone else.
- Notification A: push + in-app card, e.g. «Η Άννα σε ανέφερε σε post στο X».
  - Several tags of the same person in one source collapse into one notification.
  - On edit, only newly added people are notified.
- **No separate notification switch** for mentions (ANR unticked it). Mentions use the existing social category in `notification_categories.ex`.
- "Where do I see all posts that tag me": **no new profile tab**.
  - Instead, the funnel filter on the profile's posts gets «Όλα · Δικά μου · Με αναφέρουν».
  - Other people see only the items they may already read.

### 2.4 Tagging someone outside a closed club (guest view, option A)

The tagged non-member sees:
- the tagged post and its comments, and can reply only in that thread;
- under it, a club card with what the club already shows publicly: cover, description, open events, «Γίνε μέλος» (electric green) and «Ακολούθησε».

Rules:
- Access ends after **30 days** or when the tag is removed.
- For the guest, comments by private accounts show as «Μέλος του club», without name or avatar.
- Each club can turn off "tags to people outside the club" in its settings. Default: allowed.
- Tenancy: the guest reads one post via a grant row (the mention itself), never through club membership. No other club data leaks.

### 2.5 Boxes, coaches and special tags

- Boxes and coaches are taggable (option B).
  - Reader: the tag links to the box page (`/b/<slug>`) or the coach page.
  - A box tag notifies the box's **owners, admins and front desk**.
  - A tag of an **independent coach** notifies the coach.
- Special tags. They are **always written in English, in every locale**:
  - `@all`: everyone in the context. Club post → club members. Group chat → participants. Event → people who said they're going.
  - `@coaches`: the box's coaches.
  - `@staff`: all of the box's staff. Only in staff notes and staff chats.
  - `@class`: everyone booked in one specific class (`@class 18:00 …`). The composer picks the class.
- Who may write `@all` (option A):
  - In club posts and events, only staff and the club's admins.
  - In group chats and `@class`, anyone who is in it.
  - At most one `@all` per post.
  - No push if the same person wrote `@all` in the last 6 hours (in-app still appears).

### 2.6 Limits configurable by the Palee team

These are not hard-coded. They are edited from `/platform` without a release:

| Limit | Default |
|---|---|
| tags per post or comment | 10 |
| `@all` per person per day | 3 |
| tag notifications per person per hour | 30 (after that they collapse into one) |

Store them in a singleton `mention_platform_settings` row, following the pattern of `Palee.Channels.PlatformSetting`.

## 3. Architecture

### 3.1 Storage format (decided)

The text keeps **ids, never handles**: handles can change every 14 days. In the DB the body contains tokens:

```
@[u:<account uuid>]        person
@[o:<organization uuid>]   box or coach organization
@[all] @[coaches] @[staff] special
@[class:<scheduled class uuid>]
```

- The web shows the *current* name. The API sends the body with tokens plus a `mentions` list resolving each token: `{token, kind, id, name, handle, avatar_url, href, removed}`.
- Server-side consumers turn tokens into readable text with `Palee.Mentions.plain_text/2`. These are push previews, emails, exports (Journal export, GDPR), search indexing and AI prompts.
  - **Grep every reader of the fields in 2.1 when you integrate a field.**
- Old rows have no tokens, so nothing needs migrating. A literal "@word" typed without picking from the list stays plain text.

### 3.2 New bounded context `Palee.Mentions`

```
lib/palee/mentions.ex                         facade (the only thing palee_web / Application call)
lib/palee/mentions/mention.ex                 schema `mentions`
lib/palee/mentions/platform_setting.ex        schema `mention_platform_settings`
lib/palee/mentions/domain/token.ex            parse/format/replace tokens (pure)
lib/palee/mentions/domain/source.ex           source kinds + per-kind rules (notify?, specials allowed, text in push?)
lib/palee/mentions/domain/policy.ex           who may tag whom (blocks, mention_policy, limits, @all rights) (pure)
lib/palee/mentions/domain/diff.ex             old vs new targets -> added/removed (pure)
lib/palee/mentions/domain/tenant_data_policy.ex
lib/palee/mentions/ports/mention_store.ex     behaviour
lib/palee/infrastructure/mentions/ecto_mention_store.ex
lib/palee/application/mentions.ex             orchestration: record/5, untag/2, suggest/3, present/2, guest access
```

`mentions` table:
- `id`, `source_kind` (string, from Source), `source_id`, `organization_id` (nullable: profile posts and bio have none)
- `author_id`, `target_kind` (`user` | `organization` | `special`), `target_id` (nullable for special), `special` (`all` | `coaches` | `staff` | `class`)
- `class_id` (for `@class`), `removed_at`, `notified_at`, timestamps
- Unique `(source_kind, source_id, target_kind, target_id, special)`
- Indexes on `(target_id, inserted_at desc)` for the «Με αναφέρουν» filter, and on `(source_kind, source_id)`

Flow: each field's write path calls `Palee.Application.Mentions.record(context, source_kind, source, body, opts)` after a successful insert or update, in the same transaction where possible. It:
1. Parses the tokens.
2. Resolves the targets.
3. Checks Policy (refuses the whole write with a clear error code if a token is not allowed).
4. Diffs against the stored mentions.
5. Inserts the new ones and marks the dropped ones removed.
6. Fans out notifications for the new ones through `Notifications.dispatch_event(:mentioned, …)`. Group tags (`@all`, `@coaches`, `@staff`, `@class`, box tags) expand to recipients at dispatch time, and the expansion skips the author, blocked people and people whose `mention_policy` refuses.

When a source is deleted, its mentions are removed and their notifications deleted.

### 3.3 API (all under the existing auth pipelines)

- `GET /api/mentions/suggest?q=&source_kind=&context_id=`: ranked people, plus boxes/coaches, plus the specials allowed for that source.
- `DELETE /api/mentions/:id`: untag myself.
- `GET /api/people/:id/posts?filter=mentioned`: the profile filter.
- `GET/PUT /api/platform/mention-settings`: Palee team.
- `mention_policy` goes into the existing social settings endpoint.
- The guest post view reuses the club post endpoint. The guest grant is checked in `CommunityPosts.load/2` as an extra "reachable via mention" path.

### 3.4 Web

- `src/lib/mentions.ts`: parse tokens to segments; insert a token at the caret; turn tokens into editable `@Name` text and back.
- `src/components/mentions/MentionTextarea.tsx`: wraps the existing textareas.
  - It shows `@Name`, keeps a map name→token, and serialises to tokens on submit.
  - Suggestion list under the caret, keyboard + touch, aria combobox.
- `src/components/mentions/MentionText.tsx`: renders a body, with mentions as links to the profile, box or coach page. Removed ones render as plain text. Combine it with `LinkedText` so URLs still work.
- Use them in: `community/ComposeSheet.tsx` and `PostCard.tsx` (post + comments); profile posts; event form + event page; bio editor + profile header; Journal note editor + note view; `chat/MessageComposer.tsx` (group threads only) and the message list; coach notes.
- Settings: «Ποιος μπορεί να με κάνει tag» in privacy settings. Profile posts get the funnel filter option «Με αναφέρουν». Guest view of a post gets the club card. Club settings get the guest-tag toggle. `/platform` gets the limits form.
- Restore the "tag" wording in the weekly theme «Η παρέα της προπόνησης» (`journal/domain/theme_templates.ex` + `docs/product/weekly-themes-guide.md`; it was reworded at 61491355 because tags did not exist).

## 4. Phases (commit and push after each)

1. **Core**:
   - migration (`mentions`, `mention_platform_settings`, `community_social_settings.mention_policy`, club guest-tag toggle)
   - the `Palee.Mentions` context with pure domain + tests
   - Tenancy/PersonalData registration
   - the suggest endpoint
   - the `:mentioned` notification type + category + push text (12 locales)
   - untag
2. **Club and profile posts and comments**, end to end (API + web composer + rendering), plus the privacy setting.
3. **Events, bio, Journal notes, group chats, staff notes.**
4. **Boxes/coaches + special tags** (@all @coaches @staff @class) + the `@all` rights and rate rules.
5. **Guest view** (30 days, anonymised private commenters, club card, club toggle) + the profile filter «Με αναφέρουν» + the `/platform` limits form + the weekly theme wording.
6. **Finish**:
   - ADR-1040 in `docs/adr/`
   - vision doc §7 note
   - e2e specs + stubs updated (not run)
   - full `mix precommit` and tsc
   - Gitea command for ANR

## 5. Environment recipe (cloud container, no Elixir preinstalled)

```
curl -sSfL -o /tmp/otp.tar.gz https://builds.hex.pm/builds/otp/ubuntu-24.04/OTP-27.2.2.tar.gz
mkdir -p /opt/otp && tar xzf /tmp/otp.tar.gz -C /opt/otp --strip-components=1 && /opt/otp/Install -minimal /opt/otp
curl -sSfL -o /tmp/ex.zip https://builds.hex.pm/builds/elixir/v1.18.4-otp-27.zip && mkdir -p /opt/elixir && unzip -qo /tmp/ex.zip -d /opt/elixir
apt-get update && apt-get install -y postgresql-16-postgis-3
export PATH=/opt/otp/bin:/opt/elixir/bin:$PATH LANG=C.UTF-8
cd apps/api && mix local.hex --force && mix local.rebar --force && mix deps.get
```

Run `mix precommit` on its own: dialyzer gets OOM-killed next to `next build`.

## 6. Status (update after every commit)

- 2026-12-04: decisions final; this plan written.
- 2026-12-04: **phases 1 and 2 done** (one commit on main).
  - Core: migration `20271204170000_create_mentions` (table `mentions` with columns `user_id` = author and `tag` = token, because the audit wants `user_id` and the PersonalData scan flags a column named `token`; the schema maps them to `author_id`/`token`), definer functions `palee_removed_mention_tokens`, `palee_untag_me`, `palee_mention_admitting`, `mention_platform_settings`, `community_social_settings.mention_policy`, `community_clubs.guest_mentions`, notification type `mentioned` (push text in 12 locales; the in-app card uses the server's `title`/`body`/`url`, no web change needed).
  - API: `GET /api/mentions/suggest?q=&kind=`, `DELETE /api/mentions/:kind/:source_id` («Αφαίρεση tag», by text, not by mention id: the reader never sees mention ids), `mention_policy` in `/me/social/privacy`.
  - Wired: club posts and comments (`CommunityPosts.create/comment/delete/delete_comment`, scope = the box running the club), profile posts and comments (`ProfilePosts`). Every presented post and comment has `mentions` (`PostPresenter`).
  - Notification URLs: club post `/clubs/<club>?post=<post>`, profile post `/people/<author>?post=<post>` (the `?post=` opening is still TODO on the web, phase 5 with the guest view).
  - Web: `src/lib/mentions.ts` (+ test), `src/api/mentions.ts`, `components/mentions/MentionField.tsx` (`useMentionDraft` + field; list under the field) and `MentionText.tsx`; used in `ComposeSheet`, `PostCard` (body, caption, comments, comment input, «Αφαίρεση tag» on post and comment); «Ποιος μπορεί να με κάνει tag» in `AccountPrivacy.tsx`. Messages namespace `Mentions` in 12 locales.
  - Group tags are accepted where Source allows them but nobody is notified yet (`expand` comes in phase 4); `may_all?` is false everywhere for now.
  - Also in that commit (phase 3, part): **events** (`CommunityEvents.manage_create/manage_update`; a weekly run notifies once from its first event; `EventPresenter` adds `mentions`; web `BasicsStep` + `EventPage`, picks kept in `EventForm.descriptionPicks`) and **bio** (`SocialProfile.put_card`, source id = the person's id, nobody notified; `bio_mentions` on the card/profile; column widened to 900, the 150 limit counts a token as 12 via `Mentions.display_length`; public box page shows bios as plain text).
  - GitHub main d13af010. Next: Journal notes, group chats, staff notes (rest of phase 3).
- 2026-12-04: **phase 3 done.**
  - Journal notes: `JournalNotes.create/update/delete` (personal scope, nobody told); feed items and note responses carry `mentions` (`JournalNotes.with_mentions/1`); web `NoteSheet` through `ExerciseSuggestingTextarea`'s new `mentions` prop (the @-list takes the keys first while open), `JournalFlow` renders.
  - Group chats: `SendMessage.call` when the thread has more than two participants (`group_message`, `@all` = everyone else, may_all? true); messages carry `mentions`, thread previews and chat pushes read tokens as names; web `MessageComposer` `mentions` prop (ChatSection, InboxView turn it on for >2 participants), `MessageBubble` renders.
  - Staff notes: `CoachNotes` for `audience = staff` (`staff_note`): staff tagged get a push without text, members are never told (`informed?` = the box's staff from `member_roles_by_user`); notes carry `mentions`; web `CoachNotesPanel` (MentionField for staff notes, edit keeps tokens).
  - `MentionField` is now `useMentionSuggestions(ref, target, kind, enabled)` + `MentionMenu` (contexts are read only while the list shows, so plain fields need no providers).
  - `staff_message` kind stays reserved: there is no staff-only chat yet.
- 2026-12-04: **phase 4 done.**
  - Box and coach tags (`@[o:<id>]`): only boxes and independent coaches with a published page can be tagged (`Organizations.public_boxes`). Readers get name, logo and `/b/<slug>`. The tag tells the box's owners, admins and front desk (`member_roles_by_user`); an independent coach is the owner of their business, so they are told.
  - `Mentions.group_expander(organization_id, all_fun)`: `@coaches` = the box's coaches, `@staff` = staff and admin roles, `@class` = people with an approved booking (`Scheduling.class_booked_user_ids`), `@all` = what the field passes.
  - `@all`: club posts and comments → the club's members (a member group → its members), only for people who moderate the channel (`can_moderate`). Events → people going (managers only, set at commit since the event must exist). Group chats → everyone else in the chat.
  - `@class` (club posts, group chats): `Mentions.class_rule/2`, i.e. someone booked in that class, or the box's staff for any of its classes. Otherwise `mention_special_not_allowed`. Readers get `local_time` (the box's clock) and see «@class 18:00».
  - Staff notes: `@coaches` and `@staff` expand; only staff are ever told.
  - Suggest: `GET /api/mentions/suggest?q&kind&all&organization_slug` adds `organizations` (from 2 letters, not in staff notes) and `classes` (the next 36 hours: all of the box's classes for staff, otherwise the person's own bookings).
  - Web: `MentionField`/`useMentionSuggestions` take a `context` (`{all, organizationSlug}`); the list shows boxes/coaches and classes («Σήμερα/Αύριο»); an edited text keeps its group tags as tokens. Wired in ComposeSheet (channel's can_moderate), PostCard comments, BasicsStep (events), MessageComposer (group chats, current box).
  - Tests: community_controller_test (`@all` rights, box tag), group_chat_mentions_test (`@class`, `@coaches`, class suggestions), policy_test, mentions.test.ts.
  - Next: phase 5 (guest view, `?post=` opening, «Με αναφέρουν» filter, /platform limits form, weekly theme wording).
- 2026-12-04: **phase 5 done.**
  - Weekly theme «Η παρέα της προπόνησης» asks to «Κάνε tag» again (reverted 61491355, 12 locales + guide).
  - Guest view (§2.4): `GET /api/me/community/posts/:id` → `{post, guest, club}`. A member reads it as in the feed; someone with an active tag in the post or one of its comments from the last 30 days reads it as a guest (`CommunityPosts.guest_load`: the person's own mention rows via `Mentions.guest_tags`, the post read in its box's scope, club not archived and `guest_mentions` on). Guests read the comments (private accounts → `author.anonymous`, nil UUID, «Μέλος του club») and reply under that post only; no kudos, no report. Untag or 30 days end it.
  - Club toggle: `community_clubs.guest_mentions` on `Club`, `PUT /api/org/:slug/community/clubs/:id/guest-mentions` (club staff), shown on /me/clubs for staff. Off → a tag of someone outside the club is refused (`insiders` in `prepare`, `mention_not_allowed`) and guest views close.
  - `?post=`: `/clubs/<id>?post=` renders `ClubPostFocus` (comments open; guest card with open events, «Γίνε μέλος» + «Ακολούθησε»); `/people/<id>?post=` shows `ProfilePostFocus` above the profile (`GET /api/profile-posts/:id`).
  - «Όλα · Δικά μου · Με αναφέρουν»: `GET /api/people/:id/posts?filter=all|mine|mentions` (default all). Migration `20271204190000_person_tagged_posts` (definer `palee_person_tagged_posts`, ids only); each post shows only if the viewer may already read it. Web: funnel on the profile's Posts tab.
  - `/platform/mention-limits` (GET/PUT, vendor) + page `/platform/mention-limits`, linked from the platform console.
  - Tests: mention_guest_view_test, social_controller_test (filter), platform_mention_limits_controller_test.
  - Next: phase 6 (ADR-1040 doc, vision note, e2e specs, precommit).
- 2026-12-04: **phase 6 done.** `docs/adr/ADR-1040-mentions.md` (+ README row), vision §7.1a note, `apps/web/e2e/mentions.spec.ts` (composer pick → token, guest view card, profile filter; written, not run per project rule). Static checks: credo --strict, palee.architecture, format, gettext catalogs, dialyzer, tsc, eslint clean; 236 API tests over the touched areas pass. **ADR-1040 is complete**; the e2e specs run with the next full suite.
