# ADR-1070: Posts mix photos, videos and GIFs, up to twenty, videos up to ten minutes
Date: 2026-12-05
Status: Accepted (part 1 of 2; audio, files and the video size cap follow)

## Context
ANR (2026-12-05): «One must be able to post other multimedia in feed posts as
well.» Under ADR-157 a post carried up to ten photos **or** one video of at
most two minutes, never both, and no GIF.

ANR picked on the clickable mockup (`/mnt/project-files/milos/feed-multimedia/`,
picks in its db doc `picks/anr`): compose A (one «Πρόσθεσε πολυμέσα» that
opens the gallery for every kind), feed A (the carousel, now mixed), photos
and videos in one post, GIFs from the phone and from a GIF search, audio and
files, twenty items per post, any number of videos, videos up to ten
minutes, 720p kept. Audio, files, the video file size cap and the GIF search
wait for the remaining picks (mockup tab 4) and land in part 2.

## Decision
1. **Kinds, not a fixed pair.** `PostMediaPolicy` knows the kinds a post may
   carry (`image`, `video`, `gif`), a cap for all of them together
   (`max_items` 20) and an optional cap per kind (`@per_kind`, empty: ANR
   chose no limit on videos). `compose/1` refuses unknown kinds and counts
   over a cap; mixing is allowed. The DB cap on `media` follows (20,
   migration `20271205170000`). A new kind is one entry in the policy, one
   purpose in `MediaPolicy` and its rendering on the web.
2. **GIF = silent looping MP4.** Purpose `post_gif` (`image/gif`, sniffed
   `GIF87a`/`GIF89a`, at most 15 MB) goes through the video pipeline with
   `audio: false`: same 720p H.264, no sound track, poster frame like a
   video. It is 5–10× smaller than the GIF and streams. The feed plays it
   muted and looping while in view, with a «GIF» badge; a tap opens the
   viewer. Reduced motion or data saver: it stays still until tapped.
3. **Ten-minute videos.** `@max_video_ms` 600 000. A transcode may run
   `120 s + 2 × clip length`, the probe five minutes, and the job's Oban
   timeout follows the longest transcode plus ten minutes for storage, so a
   long clip is not killed half-way.
4. **Capabilities by kind.** `GET /api/me/media/capabilities` adds
   `max_items` and `kinds[]` (kind, purpose, content types, max bytes, max
   count, max seconds); a kind the server cannot process now (no ffmpeg) is
   left out. The flat photo/video fields stay for older clients. The web
   reads `kinds[]` (`normalizeMediaLimits`), and falls back to photos only
   when the answer is missing or malformed.
5. **Compose and feed.** One add button for every kind (multiple selection
   always), tiles show «GIF» or ▶, the carousel mixes photos, videos and
   GIFs, each slide rendered by its kind; the viewer does the same.
6. **GIF search through GIPHY, by reference.** Tenor's API closed in 2026, so
   the provider is GIPHY (rating `g`). GIPHY's terms forbid caching, storing
   or proxying its media and answers, so the browser calls GIPHY directly
   with the public key that `capabilities.gif_search` hands out (nil when the
   server has no `GIPHY_API_KEY`). A post stores only the reference
   `giphy:<id>` (`PostMediaRef`, snapshot `source: "giphy"`,
   `external_id`); readers resolve ids in batches (`GET /v1/gifs?ids=`, up to
   100) and play the MP4 rendition unchanged, labelled «GIPHY · user»; the
   search sheet says «Powered by GIPHY». A GIPHY reference while the key is
   unset is refused with `gif_search_unavailable`. The CSP allows
   `api.giphy.com` (connect) and `*.giphy.com` (img, media).

## Consequences
- Old posts are unchanged (their snapshot already says `image`/`video`).
- `mixed_media` is no longer returned by post creation; the code stays known
  to the web for older servers.
- A ten-minute phone video is often larger than the 500 MB upload cap; the
  cap is ANR's pick in part 2.
- Privacy: a viewer's browser contacts GIPHY to show a GIPHY GIF (requests
  carry no cookies or referrer). Uploaded GIFs never leave Palee.
- Operations: set the `GIPHY_API_KEY` secret (developers.giphy.com, an "API"
  app); without it the search button is hidden and nothing else changes. A
  GIF removed from GIPHY shows «This GIF isn't available».
