defmodule Palee.Media.Domain.MediaPolicy do
  @moduledoc """
  What each kind of upload is (ADR-148, ADR-157): who owns it (a gym or a
  person), which bucket it lives in, where its key goes, which types and
  sizes it accepts and how it becomes `ready`.

  - `:inspect` purposes (box photos) are re-encoded in the browser,
    which drops EXIF and GPS; only JPEG and simple WebP are accepted and
    `ImageInspector` checks the stored bytes before an object becomes `ready`.
  - `:server` purposes (post photos and videos, body photos since ADR-158)
    accept what a phone produces.
    The server decodes them, strips every metadata block, re-encodes them
    into fixed renditions and deletes the original: pending → processing →
    ready | rejected.
  """

  @client_image_types %{"image/jpeg" => "jpg", "image/webp" => "webp"}
  @post_image_types %{
    "image/jpeg" => "jpg",
    "image/png" => "png",
    "image/webp" => "webp",
    "image/heic" => "heic",
    "image/heif" => "heif"
  }
  @video_types %{"video/mp4" => "mp4", "video/quicktime" => "mov", "video/webm" => "webm"}
  @gif_types %{"image/gif" => "gif"}
  # ADR-1070: what phones, recorders and the browser's own recorder write
  # (Chrome and Firefox record WebM/Opus, Safari MP4/AAC).
  @audio_types %{
    "audio/mpeg" => "mp3",
    "audio/mp4" => "m4a",
    "audio/x-m4a" => "m4a",
    "audio/aac" => "aac",
    "audio/ogg" => "ogg",
    "audio/wav" => "wav",
    "audio/x-wav" => "wav",
    "audio/webm" => "webm"
  }
  # An audio file in a video container sniffs as that container.
  @audio_containers ~w(video/mp4 video/webm)
  @file_types %{"application/pdf" => "pdf"}
  # ADR-1090: files a message may carry, only ones that cannot run: PDF,
  # Office (OOXML) and OpenDocument packages, plain text and CSV. A ZIP is
  # opened and its entries decide (`OfficeInspector`); text must be UTF-8.
  @message_file_types %{
    "application/pdf" => "pdf",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => "docx",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => "xlsx",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation" => "pptx",
    "application/vnd.oasis.opendocument.text" => "odt",
    "application/vnd.oasis.opendocument.spreadsheet" => "ods",
    "application/vnd.oasis.opendocument.presentation" => "odp",
    "text/plain" => "txt",
    "text/csv" => "csv"
  }
  # What those files sniff as before their real type is known.
  @package_types ~w(application/zip)
  @text_types ~w(text/plain text/csv)
  # Opened in the browser (on the storage origin); the rest download.
  @inline_types ~w(application/pdf text/plain text/csv)

  @mb 1_024 * 1_024

  @purposes %{
    "box_photo" => %{
      scope: :tenant,
      bucket: :media_public,
      folder: "media/public/box",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    # ADR-190: shop product photos, like box photos (public, re-encoded in
    # the browser and inspected), uploaded by staff who manage the shop.
    "shop_product_photo" => %{
      scope: :tenant,
      bucket: :media_public,
      folder: "media/public/shop",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    # ADR-541: a programme's cover (the rendered cover and its original),
    # public like product photos: the programme page and the box website
    # show it to visitors.
    "programme_cover" => %{
      scope: :tenant,
      bucket: :media_public,
      folder: "media/public/programmes",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    # ADR-202: a branch's floor plan, drawn on by staff. Re-encoded in the
    # browser and inspected like box photos, but private: only staff of the
    # gym see it, through signed URLs.
    "floor_plan" => %{
      scope: :tenant,
      bucket: :media_private,
      folder: "media/floor-plans",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    # ADR-290: photos of a room (to get an idea of it), of the points of its
    # visual cleaning checklist and of a janitor's "after", and of a line of
    # a machine's log. Private like floor plans; the public box page shows
    # the room photos its staff chose, through signed URLs.
    "space_photo" => %{
      scope: :tenant,
      bucket: :media_private,
      folder: "media/spaces",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    "cleaning_photo" => %{
      scope: :tenant,
      bucket: :media_private,
      folder: "media/cleaning",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    "machine_photo" => %{
      scope: :tenant,
      bucket: :media_private,
      folder: "media/machines",
      kind: "image",
      processing: :inspect,
      types: @client_image_types,
      max_bytes: 8 * @mb
    },
    # ADR-158: body photos go through the post pipeline (server-stripped
    # renditions) but never into a post; private bucket, signed URLs only.
    "body_photo" => %{
      scope: :account,
      bucket: :media_private,
      folder: "media/body",
      kind: "image",
      processing: :server,
      post: false,
      types: @post_image_types,
      max_bytes: 25 * @mb
    },
    # ADR-159: an optional photo of a meal; the body-photo pipeline and
    # storage rules (private bucket, never a post, signed URLs only).
    "meal_photo" => %{
      scope: :account,
      bucket: :media_private,
      folder: "media/meals",
      kind: "image",
      processing: :server,
      post: false,
      types: @post_image_types,
      max_bytes: 25 * @mb
    },
    "post_photo" => %{
      scope: :account,
      message: true,
      bucket: :media_private,
      folder: "media/posts",
      kind: "image",
      processing: :server,
      post: true,
      types: @post_image_types,
      max_bytes: 25 * @mb
    },
    "post_video" => %{
      scope: :account,
      message: true,
      bucket: :media_private,
      folder: "media/posts",
      kind: "video",
      processing: :server,
      post: true,
      types: @video_types,
      # ADR-1070: a ten-minute phone video (4K at 60 fps is ~4 GB) fits
      # 2 GB at 1080p; ANR picked 2 GB.
      max_bytes: 2_048 * @mb
    },
    # ADR-1070: an animated GIF, transcoded like a video into a silent MP4
    # the feed loops (5–10 times smaller than the GIF, and it streams).
    "post_gif" => %{
      scope: :account,
      message: true,
      bucket: :media_private,
      folder: "media/posts",
      kind: "gif",
      processing: :server,
      post: true,
      types: @gif_types,
      max_bytes: 15 * @mb
    },
    # ADR-1070: a sound clip or voice note (picked or recorded in the app),
    # transcoded into one AAC track with no metadata. 110 MB holds ten
    # minutes of uncompressed CD-quality WAV, the largest a phone saves.
    "post_audio" => %{
      scope: :account,
      bucket: :media_private,
      folder: "media/posts",
      kind: "audio",
      processing: :server,
      post: true,
      types: @audio_types,
      sniffed: @audio_containers,
      max_bytes: 110 * @mb
    },
    # ADR-1070: a PDF, kept as it is (checked to be a PDF) and opened from
    # storage under its own name; it never runs on Palee's origin.
    "post_file" => %{
      scope: :account,
      bucket: :media_private,
      folder: "media/posts",
      kind: "file",
      processing: :verify,
      post: true,
      types: @file_types,
      max_bytes: 25 * @mb
    },
    # ADR-1090: a file in a message (person conversation or box thread),
    # kept as uploaded once its type is checked; private, signed URLs.
    "message_file" => %{
      scope: :account,
      bucket: :media_private,
      folder: "media/messages",
      kind: "file",
      processing: :verify,
      post: false,
      message: true,
      types: @message_file_types,
      sniffed: @package_types,
      max_bytes: 25 * @mb
    }
  }

  # Kinds the server turns into an MP4 (video, GIF) or an AAC track (audio):
  # all need ffmpeg.
  @video_kinds ~w(video gif)
  @transcoded_kinds ["audio" | @video_kinds]

  @statuses ~w(pending processing ready rejected)

  # Client re-encoded images.
  @max_bytes 8 * @mb
  @max_dimension 4_096
  @probe_bytes 128 * 1_024

  # Server-processed images: a decoding guard (pixels) and the renditions.
  @max_pixels 50_000_000
  @image_variants [
    %{name: "thumb", max_edge: 320, quality: 70},
    %{name: "feed", max_edge: 1_080, quality: 80},
    %{name: "full", max_edge: 2_048, quality: 82}
  ]
  @placeholder_edge 16

  # Videos: one H.264/AAC MP4 rendition, at most 720p, at most ten minutes
  # (ADR-1070; two before it). GIFs: the same, silent.
  @max_video_ms 600_000
  # Audio (ADR-1070): one AAC track, at most ten minutes.
  @max_audio_ms 600_000
  @audio_bitrate "128k"
  # A file's name as readers see it: no path, no control characters.
  @max_file_name 120
  @clip_tolerance_ms 500
  @video_max_edge 1_280
  @max_video_pixels 4_096 * 4_096

  # A transcode may run this long: a fixed allowance plus twice the clip's
  # own length (a 10′ clip at 720p `veryfast` needs well under that).
  @transcode_base_ms 120_000
  @transcode_per_clip_ms 2

  # Quota per person: open uploads (not yet in a post) and stored bytes.
  @max_open_uploads 30
  @max_account_bytes 5 * 1_024 * @mb

  # Unattached uploads older than this are swept; so are attached uploads
  # stuck before `ready` (an upload that never finished, a lost job).
  @orphan_after_seconds 24 * 3_600

  @rejections ~w(media_unreadable media_too_large invalid_media_type video_too_long
                 media_upload_missing media_processing_failed video_unavailable
                 media_processing_timeout audio_too_long)a

  def purposes, do: Map.keys(@purposes) |> Enum.sort()
  def tenant_purposes, do: for({p, %{scope: :tenant}} <- @purposes, do: p) |> Enum.sort()
  def account_purposes, do: for({p, %{scope: :account}} <- @purposes, do: p) |> Enum.sort()
  def post_purposes, do: for({p, %{post: true}} <- @purposes, do: p) |> Enum.sort()

  @doc "Purposes whose uploads a message may carry (ADR-1090)."
  def message_purposes, do: for({p, %{message: true}} <- @purposes, do: p) |> Enum.sort()

  @doc "The message purpose that takes media of `kind`, or nil (ADR-1090)."
  def message_purpose(kind) do
    Enum.find_value(@purposes, fn {purpose, spec} ->
      if Map.get(spec, :message) && spec.kind == kind, do: purpose
    end)
  end

  @doc "Whether a stored file of `content_type` opens in the browser rather than downloads."
  def inline?(content_type), do: content_type in @inline_types

  @doc "Whether a sniffed type is a package (a ZIP) whose entries decide what it is."
  def package?(sniffed_type), do: sniffed_type in @package_types
  def statuses, do: @statuses
  def rejections, do: @rejections

  @doc "Types a browser-re-encoded image may have (box photos)."
  def content_types, do: Map.keys(@client_image_types) |> Enum.sort()

  @doc "Types an upload of `purpose` may declare."
  def content_types(purpose), do: purpose |> fetch!() |> Map.fetch!(:types) |> Map.keys()

  @doc "Every type a post upload may declare."
  def post_content_types do
    for {_purpose, %{post: true, types: types}} <- @purposes,
        type <- Map.keys(types),
        uniq: true,
        do: type
  end

  def max_bytes, do: @max_bytes
  def max_bytes(purpose), do: purpose |> fetch!() |> Map.fetch!(:max_bytes)
  def max_dimension, do: @max_dimension
  def max_pixels, do: @max_pixels
  def probe_bytes, do: @probe_bytes
  def orphan_after_seconds, do: @orphan_after_seconds
  def image_variants, do: @image_variants
  def placeholder_edge, do: @placeholder_edge
  def max_video_ms, do: @max_video_ms
  def max_audio_ms, do: @max_audio_ms

  @doc "The longest clip of `purpose` (videos, GIFs, audio), or nil."
  def max_duration_ms(purpose) do
    case kind(purpose) do
      "audio" -> @max_audio_ms
      kind when kind in @video_kinds -> @max_video_ms
      _other -> nil
    end
  end

  def video_max_edge, do: @video_max_edge
  def max_open_uploads, do: @max_open_uploads
  def max_account_bytes, do: @max_account_bytes

  @doc "The scope (`:tenant` | `:account`) of a purpose."
  def scope(purpose), do: purpose |> fetch!() |> Map.fetch!(:scope)

  @doc "Logical bucket of a purpose (`:media_public` | `:media_private`)."
  def bucket(purpose), do: purpose |> fetch!() |> Map.fetch!(:bucket)

  @doc "`image`, `video`, `gif`, `audio` or `file`."
  def kind(purpose), do: purpose |> fetch!() |> Map.fetch!(:kind)

  @doc "Whether uploads of `purpose` are transcoded by ffmpeg (videos, GIFs, audio)."
  def transcoded?(purpose), do: kind(purpose) in @transcoded_kinds

  @doc "The post purpose that takes media of `kind`, or nil."
  def post_purpose(kind) do
    Enum.find_value(@purposes, fn {purpose, spec} ->
      if Map.get(spec, :post) && spec.kind == kind, do: purpose
    end)
  end

  @doc "`:inspect` (browser re-encoded), `:server` (processed here) or `:verify` (kept as uploaded once its type is checked)."
  def processing(purpose), do: purpose |> fetch!() |> Map.fetch!(:processing)

  def public?(purpose), do: bucket(purpose) == :media_public

  @doc """
  Validates an upload request and returns the object key relative to its
  owner's prefix (`organizations/<id>/` or `users/<id>/`, added by storage).
  A processed upload gets its own folder: the original and its renditions.
  """
  def allocate(purpose, content_type, byte_size, id) when is_binary(id) do
    with {:ok, spec} <- fetch(purpose),
         {:ok, extension} <- extension(spec, content_type),
         :ok <- validate_size(byte_size, spec.max_bytes) do
      {:ok,
       %{
         scope: spec.scope,
         bucket: spec.bucket,
         relative_key: relative_key(spec, id, extension),
         content_type: content_type,
         max_bytes: spec.max_bytes
       }}
    end
  end

  defp relative_key(%{processing: :server, folder: folder}, id, extension),
    do: "#{folder}/#{id}/original.#{extension}"

  defp relative_key(%{folder: folder}, id, extension), do: "#{folder}/#{id}.#{extension}"

  @doc "Key of a rendition next to a processed upload's original."
  def variant_key(object_key, name, extension) when is_binary(object_key),
    do: Path.dirname(object_key) <> "/#{name}.#{extension}"

  @doc "Validates what was stored against what was requested (browser re-encoded images)."
  def validate_stored(expected_content_type, %{content_type: actual} = inspected, byte_size) do
    cond do
      actual != expected_content_type ->
        {:error, :media_type_mismatch}

      not is_integer(byte_size) or byte_size <= 0 ->
        {:error, :media_upload_missing}

      byte_size > @max_bytes ->
        {:error, :media_too_large}

      inspected.width > @max_dimension or inspected.height > @max_dimension ->
        {:error, :media_too_large}

      true ->
        :ok
    end
  end

  @doc """
  Validates a processed upload's stored bytes: the type its leading bytes
  show must be one the purpose accepts (whatever the browser declared), and
  its size within the purpose's cap. Returns the real type.
  """
  def validate_upload(purpose, sniffed_type, byte_size) do
    spec = fetch!(purpose)

    cond do
      not is_integer(byte_size) or byte_size <= 0 -> {:error, :media_upload_missing}
      not accepts?(spec, sniffed_type) -> {:error, :invalid_media_type}
      byte_size > spec.max_bytes -> {:error, :media_too_large}
      true -> {:ok, sniffed_type}
    end
  end

  @doc """
  The type a verified upload is stored as: the sniffed one, except that
  plain text declared as CSV stays CSV (both are text; the name says which).
  """
  def stored_type(declared, "text/plain") when declared in @text_types, do: declared
  def stored_type(_declared, sniffed), do: sniffed

  defp accepts?(spec, sniffed_type),
    do: Map.has_key?(spec.types, sniffed_type) or sniffed_type in Map.get(spec, :sniffed, [])

  @doc "Whether a decoded image may be processed (a decompression-bomb guard)."
  def validate_image(%{width: width, height: height})
      when is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    if width * height > @max_pixels, do: {:error, :media_too_large}, else: :ok
  end

  def validate_image(_probe), do: {:error, :media_unreadable}

  @doc "Whether a probed video (or GIF) may be transcoded: it has a picture and lasts at most ten minutes."
  def validate_video(%{has_video: false}), do: {:error, :media_unreadable}

  def validate_video(%{duration_ms: duration, width: width, height: height})
      when is_integer(duration) and is_integer(width) and is_integer(height) and width > 0 and
             height > 0 do
    cond do
      duration <= 0 -> {:error, :media_unreadable}
      duration > @max_video_ms + @clip_tolerance_ms -> {:error, :video_too_long}
      width * height > @max_video_pixels -> {:error, :media_too_large}
      true -> :ok
    end
  end

  def validate_video(_probe), do: {:error, :media_unreadable}

  @doc "Whether a probed audio file may be transcoded: it has sound and lasts at most ten minutes."
  def validate_audio(%{has_audio: true, duration_ms: duration}) when is_integer(duration) do
    cond do
      duration <= 0 -> {:error, :media_unreadable}
      duration > @max_audio_ms + @clip_tolerance_ms -> {:error, :audio_too_long}
      true -> :ok
    end
  end

  def validate_audio(_probe), do: {:error, :media_unreadable}

  @doc "How to transcode a probed audio file into one AAC track."
  def audio_spec(duration_ms \\ @max_audio_ms) do
    %{
      max_duration_ms: @max_audio_ms,
      bitrate: @audio_bitrate,
      timeout_ms: transcode_timeout_ms(duration_ms)
    }
  end

  @doc """
  The name a file is shown and saved under: the last path segment of what
  the browser sent, without control or quote characters, at most
  #{@max_file_name} characters, ending in the extension of its type.
  Nil when the purpose keeps no name.
  """
  def file_name(purpose, name, content_type \\ nil) do
    case fetch(purpose) do
      {:ok, %{kind: "file", types: types}} ->
        clean_file_name(name, Map.get(types, content_type) || default_extension(types))

      _other ->
        nil
    end
  end

  # A one-type purpose (post_file) has its only extension; a file of a
  # several-type purpose whose type is not known yet is named as a PDF until
  # its stored bytes say what it is (`file_name/3` again, with the type).
  defp default_extension(types) when map_size(types) == 1, do: types |> Map.values() |> hd()
  defp default_extension(types), do: Map.get(types, "application/pdf", "bin")

  defp clean_file_name(name, extension) when is_binary(name) do
    base =
      name
      |> String.split(["/", "\\"])
      |> List.last()
      |> String.replace(~r/[\p{Cc}\p{Cf}"\\]/u, "")
      |> String.trim()
      |> String.replace(~r/\.#{Regex.escape(extension)}\z/i, "")
      |> String.slice(0, @max_file_name - String.length(extension) - 1)
      |> String.trim()

    if base == "", do: "document.#{extension}", else: "#{base}.#{extension}"
  end

  defp clean_file_name(_name, extension), do: "document.#{extension}"

  @doc "What processing a stored upload needs, for the processor adapters."
  def image_spec, do: %{variants: @image_variants, placeholder_edge: @placeholder_edge}

  @doc """
  How to transcode a probed clip of `kind`: a video keeps its sound, a GIF
  becomes silent. The run may last `timeout_ms`, which grows with the clip.
  """
  def video_spec(kind \\ "video", duration_ms \\ @max_video_ms)
      when kind in @video_kinds do
    %{
      max_edge: @video_max_edge,
      max_duration_ms: @max_video_ms,
      audio: kind == "video",
      timeout_ms: transcode_timeout_ms(duration_ms)
    }
  end

  @doc "How long one transcode of a clip lasting `duration_ms` may run."
  def transcode_timeout_ms(duration_ms) when is_integer(duration_ms) and duration_ms > 0,
    do:
      @transcode_base_ms +
        @transcode_per_clip_ms * min(duration_ms, max(@max_video_ms, @max_audio_ms))

  def transcode_timeout_ms(_duration_ms),
    do: transcode_timeout_ms(max(@max_video_ms, @max_audio_ms))

  @doc "The longest a whole processing job may run (the longest transcode, then storage)."
  def max_processing_ms, do: transcode_timeout_ms(nil) + 10 * 60_000

  @doc "Whether a person may start another upload."
  def check_quota(%{open_uploads: open, bytes: bytes}) do
    cond do
      open >= @max_open_uploads -> {:error, :media_quota_exceeded}
      bytes >= @max_account_bytes -> {:error, :media_quota_exceeded}
      true -> :ok
    end
  end

  @doc "Whether a processing error rejects the upload (others are retried)."
  def rejection?(reason), do: reason in @rejections

  @doc "Whether an unattached upload created at `inserted_at` is an orphan at `now`."
  def orphan?(%{attached_at: nil, inserted_at: inserted_at}, %DateTime{} = now),
    do: DateTime.diff(now, inserted_at) >= @orphan_after_seconds

  def orphan?(_media, _now), do: false

  defp fetch(purpose) do
    case Map.fetch(@purposes, purpose) do
      {:ok, spec} -> {:ok, spec}
      :error -> {:error, :invalid_media_purpose}
    end
  end

  defp fetch!(purpose) do
    {:ok, spec} = fetch(purpose)
    spec
  end

  defp extension(spec, content_type) do
    case Map.fetch(spec.types, content_type) do
      {:ok, extension} -> {:ok, extension}
      :error -> {:error, :invalid_media_type}
    end
  end

  defp validate_size(size, max) when is_integer(size) and size > 0 and size <= max, do: :ok

  defp validate_size(size, _max) when is_integer(size) and size > 0,
    do: {:error, :media_too_large}

  defp validate_size(_size, _max), do: {:error, :invalid_media_size}
end
