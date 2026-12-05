# ADR-1090: Messages carry photos, videos, GIFs, files and locations, and can be searched
Date: 2026-12-05
Status: Accepted

## Context
ANR (2026-12-05): «in messages they must be able to scroll up and down the
convo, attach files, gps location and multimedia and search the whole convo
(match text typed in searcher at any place in word and show the search
result items in list with context and the typed word highlighted)».

Before this ADR a person conversation (ADR-193 §3, `person_messages`) and a
box thread (ADR-140, `messaging_messages`) held text only; older messages
came on a «Παλαιότερα μηνύματα» button; nothing could be searched.

ANR picked on the clickable mockup
(`/mnt/project-files/milos/messages-media-search/`, db doc `picks/anr`):
scroll A (older pages load by themselves, the day stays pinned on top, a
«↓ νέα» button), attach A (one «+» opening Photos & videos · File ·
Location), files up to 25 MB and only safe types, no voice notes, the same in
box and coach threads, location C (current position, a point picked on the
map, and live location for 15′, 1 h or 8 h), search B (results as a list
with context and the match highlighted, then «3 από 12 ↑↓» inside the
conversation), file and place names searchable, and search across all
conversations too.

## Decision
1. **One attachments domain, two consumers.** `Palee.MessageAttachments`
   (pure `Domain.AttachmentPolicy`) owns what a message may carry: kinds
   (`image`, `video`, `gif`, `file`, `location`), at most ten per message,
   at most one location, a location's validation (WGS84 range, accuracy,
   label ≤ 120), live durations (15, 60, 480 minutes), the snapshot entry a
   message keeps of each upload and the searchable text of a message
   (its file names and place labels). Person conversations and box threads
   both call it; neither knows the other.
2. **Uploads are Media.** Photos, videos and GIFs are the post purposes
   (`post_photo`, `post_video`, `post_gif`, now also `message: true`): same
   processing, limits and renditions as posts. Files are a new purpose
   `message_file` (account scope, private bucket, `:verify`, 25 MB): PDF,
   Word/Excel/PowerPoint (OOXML), OpenDocument, plain text and CSV. A ZIP
   upload is downloaded and its entry list decides (`OfficeInspector`): an
   OOXML or ODF package passes, anything else (an APK, a JAR, a plain ZIP)
   is `invalid_media_type`. Text must be UTF-8 without NUL bytes. Only PDF
   and text open inline (on the storage origin); Office files download
   (`Content-Disposition: attachment`).
3. **A message keeps a snapshot.** `attachments` (jsonb, ordered) and
   `attachments_status` (`ready` | `processing` | `failed`) live on the
   message row, like a post's media (ADR-157): readers never read media rows
   across people. `MediaConsumers` refreshes the snapshot when an upload
   finishes, as the uploader, under a row lock. URLs are signed per read.
   A message may now have an empty body when it has attachments.
4. **Location is data, not a file.** An entry `{kind: "location", mode:
   current | pinned | live, lat, lng, accuracy_m, label, live_until,
   updated_at}`. The map is drawn by Palee (as «Γύρω μου»); «Άνοιγμα σε
   χάρτες» opens the device's maps. A live location is updated by its
   author only, while `live_until` is in the future
   (`PUT …/messages/:id/location`), and stopped at any time
   (`DELETE …/location`, sets `live_until` to now). Each change is pushed to
   the conversation in real time. In a browser it moves while the
   conversation is open (watchPosition, at most every 15 s or 25 m); in the
   store apps it also moves in the background (see "Apps: background live
   location"). The bubble says when the last update was.
5. **Search is on the server.** Each message stores `search_text`, a
   generated column `palee_search_fold(body || ' ' || attachments_text)`:
   lower case, Greek and Latin accents removed, final sigma as sigma,
   Cyrillic folded. A GIN trigram index (`pg_trgm`) serves
   `search_text LIKE %q%`, so a query matches anywhere inside a word. The
   query is folded by the same SQL function; `%`, `_` and `\` are escaped.
   From 2 characters, newest first, 20 a page with a keyset cursor. The
   server returns each hit as a snippet (about 40 characters around the
   first match) split into segments `{text, match}` (`SearchSnippet`), so
   every client highlights the same way. Search in one conversation
   (`GET /api/me/conversations/:id/search`, `GET
   /api/messaging/threads/:id/search`) and in all person conversations
   (`GET /api/me/conversations/search`), grouped by conversation on the
   client, merged with the current box's threads.
6. **Jump to a message.** `GET …/messages?around=<id>` answers the page
   around it (15 older, the message, 15 newer) with `next_cursor` (older)
   and `newer_cursor` (newer, null at the latest); `after=<cursor>` pages
   forward. The conversation keeps loading in both directions from there.
7. **Scroll.** Older pages load when the reader comes within 600 px of the
   top, keeping the reading position; the day of the topmost message stays
   pinned; a «↓» button with the count of new messages appears once the
   reader has scrolled up.

## Consequences
- Migration `20271205210000`: `palee_search_fold`, `attachments`,
  `attachments_status`, `attachments_text`, `search_text` and its GIN index
  on both message tables; body may be empty when attachments exist; an
  UPDATE policy lets only the author change their own message's
  attachments (snapshot refresh, live location).
- `message_file` uploads count in the person's media quota; they are
  released with their message's conversation like post media with posts.
- Voice notes are not offered (ANR left them off).
- In a browser, live location pauses when the page closes and resumes when
  it opens, within `live_until`. The store apps need a new build to move it
  in the background, and Google Play's background-location declaration.

## Web (implemented)

- `components/messages/`: «+» sheet (`AttachButton`), picked pieces with progress (`ComposeAttachments`), `LocationSheet` (now · pinned with address search · live 15′/1 h/8 h), `MessageAttachmentsView` (media as in posts, file rows, location card with «Άνοιγμα σε χάρτες» and «Σταμάτα»), `MessageSearch` (list, then «X από N ↑↓»), `useChatScroll` (auto-load older within 600 px of the top, floating day, «↓» with new-message count).
- Person conversations: one page set per anchor (`latest` or a search result's message id), paging back with `cursor` and forward with `after`. Box threads: `useChat` keeps a detached window after a jump and pages with `before_id`/`after_id`.
- The inbox search also lists matches inside all person conversations («Στα μηνύματα»); a result opens `/messages/<id>?message=<message id>`.
- Live location in a browser is sent with `watchPosition` while the conversation is open (every 15 s, or after 25 m but not within 5 s).

## Apps: background live location

- `@capacitor-community/background-geolocation` 1.3.2 (MIT) in `apps/mobile`. iOS: `UIBackgroundModes` `location` (blue status bar while it runs), usage strings say so. Android: a foreground service with a persistent notification («Ζωντανή τοποθεσία», `ic_stat_palee`), `android.useLegacyBridge: true` so callbacks reach the web view after 5 minutes in the background.
- Web: capability `backgroundLocation`; `lib/platform/background-location.ts` keeps one live location at a time outside any screen, so it goes on on other screens and in the background. It starts when your newest live location appears, stops at `live_until`, on `live_location_ended` (stopped on another device), when location is turned off for Palee, or when a newer one replaces it. Same throttling as the browser (25 m filter in the plugin).
- The PUT goes with `native: true` (`apiRequest`): inside the apps through CapacitorHttp, which Android does not throttle in the background as it does the web view's fetch.
- Precise location is declared in `config/data-collection.json` (privacy manifest, Data safety).
- A new box message's realtime event carries `has_attachments`; the reader fetches the message (`around_id`) for its signed URLs, and `message_updated` refreshes one message.
