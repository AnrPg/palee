# ADR-1000: Journal and Feed up front (tour, Feed card, reminders, Feed tiers)
Date: 2026-12-03
Status: Accepted

## Context
ANR (2026-12-03): the Journal is one of Palee's central features and was undersold. It should be in the first steps of the tour, and new and quiet people should be prompted (in-app and push) to write in it or share in the Feed. ANR also wants Feed sharing to build a global community. A research report and clickable mockups were made; ANR picked every recommendation except the default share audience, which is «Φίλοι».

## Decision
**Tour and first entry.** Journal is step 2 of the member and athlete tours. Its title is «Journal», with the subtitle «Η ιστορία σου, WOD με WOD». The first entry is written there: a 1-tap mood, an optional starter phrase, and text. A plain mood note may now carry `feel` (1..3) without a class. Migration `20271203150000` loosens `journal_notes_feel_check` to `feel IS NULL AND scheduled_class_id IS NULL OR feel BETWEEN 1 AND 3 AND topic = 'mood'`.

**Pushes («Υπενθυμίσεις Journal»).** `Journal.Domain.NudgePolicy` (pure) decides the push:
- **Skips:** nothing when the setting is `never`, when the person wrote or posted that local day, or when a push went out today or yesterday.
- **Week one:** days 1, 3 and 6 after sign-up.
- **After week one:** at most 2 a week (`few`, the default) or 4 (`often`), and only after 2 quiet days (`few`) or 1 (`often`).
- **Silence:** with 7 or 14 days since the last Journal entry or post, one push on each of those days, then nothing until the person is back.
- **Recap:** on Sunday evening at 20:30, «Η εβδομάδα σου» replaces the day's push when the week had an entry.

**Timing and wording.**
- The send minute is random but stable per person and day, inside 17:00–21:30 local.
- From 2 weeks after sign-up, once there are ≥5 active moments in 30 days, the window moves to the median active minute −60/+30, kept inside 09:00–21:30.
- Templates: 3 for week one, 10 regular, 2 social (they name people the person follows who posted in the last 2 days), 2 for day 7, 2 for day 14, plus the recap. No template repeats to the same person within 14 days.

**Scheduling.** `JournalNudgePlannerJob` runs hourly at :05. For each member or athlete whose local hour is 08, it schedules one `JournalNudgeJob` (unique per person and day). The job checks again before it sends.

**Settings.** New notification category `journal_reminders` (types `journal_nudge`, `journal_weekly_recap`). The frequency is stored in `journal_nudge_settings` (`often`/`few`/`never`), with no row meaning `few`.

**Feed card.** `GET /me/journal/prompt` and `POST /me/journal/prompt/dismiss`. There is one slot per local day, recorded in `journal_nudges` (channel `card`). The kinds, in priority order:
- `class`: «Πώς πήγε;» was sent within 6 hours and is not yet answered, logged or noted.
- `pr`: a PR from the last 2 days that is not shared.
- `hello`: an account aged ≤14 days with no post.
- `day`: the first open of the day, with a rotating question.

✕ closes the slot until tomorrow and snoozes that kind for 3 days. The card is only on the Feed page, so it never interrupts booking, payment or a WOD.

**Summary.** `GET /me/journal/summary` returns:
- the weekly streak (`Journal.Domain.WeeklyStreak`): 3 entries make a week, and one missed week a month is covered by a pass;
- this week's numbers (shareable);
- memories: the note written one month and one year ago.

**Feed tiers.** `GET /me/feed?tier=friends|box|palee`:
- `friends`: profile posts of people followed, plus own.
- `box`: club posts and posts of followed boxes.
- `palee`: public profile posts of everyone, without blocked people.

`GET /me/feed/theme` gives the week's theme from `palee_weekly_themes`, a platform table written by the Palee team through `/api/platform/weekly-themes`. The first 8 weeks are seeded.

**Theme templates.** `GET /api/platform/weekly-themes/templates` serves `Palee.Journal.Domain.ThemeTemplates`: 18 themes in six groups (`progress`, `wod`, `community`, `recovery`, `mindset`, `season`) and 5 athlete-of-the-week story patterns with one `{feat}`. Every text is in all 12 app locales and gender-neutral where the language allows. Ids are stable slugs, never reused. A guard test checks locales, lengths and `{feat}`. Migration `20271203160000_refine_palee_weekly_themes` rewrites the 8 seeded weeks (only rows with no `created_by_id`) from these templates; the week holding 1 January gets «Ο απολογισμός της χρονιάς» and the week after «Νέα χρονιά, νέος στόχος». The team's guide is `docs/product/weekly-themes-guide.md`.

**First post.** `FirstPostWelcomeJob`: after a person's very first post (club or profile), up to 20 followers and, for a club post, the box's coaches get `community_first_post` («Πρώτη ανάρτηση: X 👋»).

**Default share audience.** «Φίλοι» (profile, followers).

## Data
- `journal_nudge_settings` and `journal_nudges`: account tables with owner RLS. They are in the tenancy audit and the personal-data catalog.
- `palee_weekly_themes`: platform-administered.
- `palee_my_journal_activity(since, limit)` and `palee_my_post_count()`: SECURITY DEFINER functions that read only `app.user_id`'s own Journal entries and posts across every box. Club posts are tenant-scoped, so the person's own session cannot see their posts in other boxes.
- Migration `20271203151000_journal_nudges`: also adds the three notification types.

## Alternatives Considered
- **Pop-ups instead of a Feed card:** about half are closed unread, and they interrupt flows.
- **Fully random push times:** many land at work or early morning, when people don't answer.
- **A weekly push forever after silence:** it reads as nagging and is the first reason people turn notifications off.
- **Daily streaks:** they punish rest days, which matter in training.

## Consequences
- **Template text:** push text lives in the gettext `notifications` catalogue (12 locales). A new template needs a clause in `PushMessageBuilder.journal_nudge_texts/3` and its strings.
- **Cost:** the planner touches each person once a day, with one definer query and two small reads.

## Implementation Notes
- Hexagonal layout:
  - ports `Journal.Ports.NudgeStore` and `NudgeScheduler`;
  - adapters `EctoNudgeStore` and `ObanNudgeScheduler`, which schedule nothing where Oban is not started;
  - application services `JournalNudges`, `WeeklyThemes` and `FirstPostWelcome`.
- Tests:
  - `nudge_policy_test.exs` and `weekly_streak_test.exs`;
  - `journal_nudges_test.exs` (RLS);
  - `journal_nudge_controller_test.exs`.
