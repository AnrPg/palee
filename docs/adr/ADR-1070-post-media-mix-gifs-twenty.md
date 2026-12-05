# ADR-1070: Posts mix photos, videos, GIFs, audio and PDFs, up to twenty, clips up to ten minutes
Date: 2026-12-05
Status: Accepted

## Context
ANR (2026-12-05): «One must be able to post other multimedia in feed posts as
well.» Under ADR-157 a post carried up to ten photos **or** one video of at
most two minutes, never both, and no GIF.

ANR picked on the clickable mockup (`/mnt/project-files/milos/feed-multimedia/`,
picks in its db doc `picks/anr`): compose A (one «Πρόσθεσε πολυμέσα» that
opens the gallery for every kind), feed A (the carousel, now mixed), photos
and videos in one post, GIFs from the phone and from a GIF search, audio and
files, twenty items per post, any number of videos, videos up to ten
minutes, 720p kept. Then (mockup tab 4): videos up to 2 GB, audio up to ten
minutes and recorded in the app, files as PDF only up to 25 MB, audio and
files listed below the carousel.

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

7. **Audio.** Purpose `post_audio` (MP3, M4A/AAC, Ogg, WAV, WebM; at most
   110 MB, which holds ten minutes of CD-quality WAV) goes through ffmpeg
   into one AAC 128 kb/s M4A, with no metadata and no cover art; at most ten
   minutes (`audio_too_long`). The sniffer reads MP3/ADTS frames, `ID3`,
   `OggS`, `RIFF…WAVE` and `ftypM4A`; a recording in a WebM/MP4 container is
   accepted as audio (`sniffed`). Compose records in the app
   (`MediaRecorder`: Opus in WebM, or AAC in MP4 on Safari), stops at the
   cap, plays it back, then uploads it like a picked file.
8. **PDF files.** Purpose `post_file` (processing `:verify`): the stored
   bytes must start with `%PDF-` and be at most 25 MB; the object is kept
   as uploaded and is `ready` at once. Its name (`file_name`, a new column,
   cleaned: last path segment, no control or quote characters, at most 120
   characters, `.pdf`) is shown and used by a presigned URL that answers
   `Content-Type: application/pdf` and `Content-Disposition: inline;
   filename*=UTF-8''…`, so it opens on the storage origin, never Palee's.
9. **Below the carousel.** The feed shows photos, videos and GIFs in the
   carousel and lists audio (play/pause, seek, one at a time) and PDFs
   (name, size, opens in a new tab) under it. The profile grid uses the
   first item with a picture Palee stores.
10. **Video size.** `post_video` takes up to 2 GB.

## Consequences
- Old posts are unchanged (their snapshot already says `image`/`video`).
- `mixed_media` is no longer returned by post creation; the code stays known
  to the web for older servers.
- A 2 GB upload is downloaded to the API pod's temporary directory to be
  transcoded: the pod needs that much ephemeral storage per job running.
- PDF metadata (author, title) is not stripped: the person chose to share
  that document, unlike a camera's GPS. A PDF's scripts never run on Palee's
  origin.
- Privacy: a viewer's browser contacts GIPHY to show a GIPHY GIF (requests
  carry no cookies or referrer). Uploaded GIFs never leave Palee.
- Operations: set the `GIPHY_API_KEY` secret (developers.giphy.com, an "API"
  app); without it the search button is hidden and nothing else changes. A
  GIF removed from GIPHY shows «This GIF isn't available».
