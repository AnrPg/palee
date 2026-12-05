# ADR-1050: The Feed has one bar, and the Journal card fits its question and its hour
Date: 2026-12-05
Status: Accepted

## Context
ANR found three things that felt out of place on a phone (2026-12-05 01:17):
- The Feed had two bars that looked the same: «Οι δικοί μου | Γύρω μου»
  and, lower, «Φίλοι · Box · Palee». «Palee» (everyone's posts) sat under
  «Οι δικοί μου».
- The Journal card asked «Πώς κοιμήθηκες;» and answered with
  «😕 Δύσκολα · 🙂 Καλά · 🔥 Τέλεια» and «Σήμερα ένιωσα · Θέλω να · Δύσκολο
  ήταν», the words of another question, and asked it at 01:17.
- «Πώς πήγε η προπόνηση;» came after a booked class the person never went
  to, and the push «Θυμάσαι το τελευταίο σου WOD;» went to people with no
  recent WOD.

ANR picked every option on the clickable mockup
(`/mnt/project-files/milos/feed-bars-journal-card/`), and asked for
«Με τι ένταση θα προπονηθείς αύριο;» with answers that agree with it.

## Decision
1. **One bar**: «Φίλοι · Box · Palee · Γύρω μου», from the closest people to
   the farthest, on Αρχική and on Γύρω μου alike (`ScopeToggle`). The tier
   is shared through `useFeedTier`; the first visit opens on Box with a
   club, else Palee. Apple's HIG and NN/g advise against nested rows of
   tabs; X and Threads keep one row.
2. **Answers per question**: each «day» question has its own three answers
   and faces and its own starter phrases (`day-questions.ts`, labels under
   `JournalPromo.card.day.answers|starters` in 12 locales). The value kept
   stays 1–3. A tap alone saves «question answer» as the note's text.
3. **The hour**: «Πώς κοιμήθηκες;» only 05:00–11:59; «Τι πήγε καλά»,
   «Ευγνωμοσύνη» and «Αύριο» only from 17:00; otherwise (after midnight
   too) only questions that fit any hour (`NudgePolicy.day_question_fits?`).
   Today's question stays all day while it fits, then gives way.
4. **«Πήγες;»**: 15′ after a class without a check-in, the push and the
   Feed card first ask «Πήγες στο {class};» with «Ναι, πήγα» (then «Πώς
   πήγε;») and «Όχι σήμερα», which takes the question away (notification
   and card) and changes no attendance
   (`POST /api/org/:slug/me/classes/:id/not-today`, push actions `went`,
   `not_today`).
5. **«Θυμάσαι το τελευταίο σου WOD;»** only after a check-in, a log or a
   finished run in the last 7 days.

## Consequences
- New «day» questions must declare their faces, starters and hours.
- The old `Around.scopeClubs` label and `JournalPromo.entry.starter` are gone.
