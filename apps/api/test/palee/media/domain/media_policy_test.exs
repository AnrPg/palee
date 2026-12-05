defmodule Palee.Media.Domain.MediaPolicyTest do
  use ExUnit.Case, async: true

  alias Palee.Media.Domain.MediaPolicy

  test "allocates keys per purpose under the owner's media folder" do
    assert {:ok,
            %{scope: :tenant, bucket: :media_public, relative_key: "media/public/box/abc.jpg"}} =
             MediaPolicy.allocate("box_photo", "image/jpeg", 1_000, "abc")

    assert {:ok,
            %{
              scope: :account,
              bucket: :media_private,
              relative_key: "media/posts/abc/original.heic"
            }} =
             MediaPolicy.allocate("post_photo", "image/heic", 1_000, "abc")

    assert {:ok, %{scope: :account, relative_key: "media/posts/abc/original.mov"}} =
             MediaPolicy.allocate("post_video", "video/quicktime", 1_000, "abc")

    assert {:ok,
            %{
              scope: :account,
              bucket: :media_private,
              relative_key: "media/body/abc/original.heic"
            }} = MediaPolicy.allocate("body_photo", "image/heic", 1_000, "abc")

    # ADR-158: body photos are processed like post photos but never posted.
    assert MediaPolicy.processing("body_photo") == :server
    refute "body_photo" in MediaPolicy.post_purposes()
  end

  test "rejects unknown purposes, types and sizes" do
    assert {:error, :invalid_media_purpose} = MediaPolicy.allocate("avatar", "image/jpeg", 1, "a")
    assert {:error, :invalid_media_type} = MediaPolicy.allocate("box_photo", "image/png", 1, "a")

    assert {:error, :invalid_media_type} =
             MediaPolicy.allocate("box_photo", "image/svg+xml", 1, "a")

    assert {:error, :invalid_media_size} = MediaPolicy.allocate("box_photo", "image/jpeg", 0, "a")

    assert {:error, :media_too_large} =
             MediaPolicy.allocate("box_photo", "image/jpeg", MediaPolicy.max_bytes() + 1, "a")
  end

  test "the stored object must match what was requested" do
    inspected = %{content_type: "image/jpeg", width: 100, height: 100}
    assert :ok = MediaPolicy.validate_stored("image/jpeg", inspected, 10)

    assert {:error, :media_type_mismatch} =
             MediaPolicy.validate_stored("image/webp", inspected, 10)

    assert {:error, :media_upload_missing} =
             MediaPolicy.validate_stored("image/jpeg", inspected, 0)

    assert {:error, :media_too_large} =
             MediaPolicy.validate_stored("image/jpeg", %{inspected | width: 5_000}, 10)
  end

  test "post uploads accept what a phone produces, within each kind's cap" do
    assert {:error, :invalid_media_type} = MediaPolicy.allocate("post_photo", "video/mp4", 1, "a")

    assert {:error, :invalid_media_type} =
             MediaPolicy.allocate("post_video", "image/jpeg", 1, "a")

    assert {:error, :invalid_media_type} = MediaPolicy.allocate("post_photo", "image/gif", 1, "a")

    assert {:error, :media_too_large} =
             MediaPolicy.allocate(
               "post_photo",
               "image/png",
               MediaPolicy.max_bytes("post_photo") + 1,
               "a"
             )

    assert {:ok, _video} =
             MediaPolicy.allocate(
               "post_video",
               "video/mp4",
               MediaPolicy.max_bytes("post_photo") + 1,
               "a"
             )

    assert MediaPolicy.kind("post_video") == "video"
    assert MediaPolicy.kind("post_gif") == "gif"
    assert MediaPolicy.processing("post_photo") == :server
    assert MediaPolicy.processing("box_photo") == :inspect
  end

  test "the stored bytes of a post upload decide its type" do
    assert {:ok, "image/heic"} = MediaPolicy.validate_upload("post_photo", "image/heic", 10)

    assert {:error, :invalid_media_type} =
             MediaPolicy.validate_upload("post_photo", "video/mp4", 10)

    assert {:error, :media_upload_missing} =
             MediaPolicy.validate_upload("post_photo", "image/png", 0)

    assert {:error, :media_too_large} =
             MediaPolicy.validate_upload(
               "post_photo",
               "image/png",
               MediaPolicy.max_bytes("post_photo") + 1
             )
  end

  test "images too large to decode and videos over ten minutes are rejected" do
    assert :ok = MediaPolicy.validate_image(%{width: 4_032, height: 3_024})

    assert {:error, :media_too_large} =
             MediaPolicy.validate_image(%{width: 10_000, height: 10_000})

    assert {:error, :media_unreadable} = MediaPolicy.validate_image(%{width: 0, height: 10})

    video = %{duration_ms: 599_000, width: 1_920, height: 1_080, has_video: true}
    assert :ok = MediaPolicy.validate_video(video)
    assert :ok = MediaPolicy.validate_video(%{video | duration_ms: 600_400})
    assert {:error, :video_too_long} = MediaPolicy.validate_video(%{video | duration_ms: 601_000})
    assert {:error, :media_unreadable} = MediaPolicy.validate_video(%{video | has_video: false})
    assert {:error, :media_unreadable} = MediaPolicy.validate_video(%{video | duration_ms: 0})
  end

  test "renditions sit next to the original" do
    assert MediaPolicy.variant_key("users/u/media/posts/m/original.heic", "feed", "webp") ==
             "users/u/media/posts/m/feed.webp"
  end

  test "the quota caps open uploads and stored bytes" do
    assert :ok = MediaPolicy.check_quota(%{open_uploads: 3, bytes: 1_000})

    assert {:error, :media_quota_exceeded} =
             MediaPolicy.check_quota(%{open_uploads: MediaPolicy.max_open_uploads(), bytes: 0})

    assert {:error, :media_quota_exceeded} =
             MediaPolicy.check_quota(%{open_uploads: 0, bytes: MediaPolicy.max_account_bytes()})
  end

  test "processing failures that reject versus retry" do
    assert MediaPolicy.rejection?(:video_too_long)
    assert MediaPolicy.rejection?(:media_unreadable)
    refute MediaPolicy.rejection?(:media_storage_unavailable)
  end

  test "unattached uploads become orphans after a day" do
    now = ~U[2026-10-18 12:00:00Z]
    assert MediaPolicy.orphan?(%{attached_at: nil, inserted_at: ~U[2026-10-17 11:59:59Z]}, now)
    refute MediaPolicy.orphan?(%{attached_at: nil, inserted_at: ~U[2026-10-18 00:00:00Z]}, now)
    refute MediaPolicy.orphan?(%{attached_at: now, inserted_at: ~U[2026-10-01 00:00:00Z]}, now)
  end

  test "GIFs are post uploads transcoded like videos, silently (ADR-1070)" do
    assert "post_gif" in MediaPolicy.post_purposes()
    assert "image/gif" in MediaPolicy.post_content_types()
    assert MediaPolicy.transcoded?("post_gif")
    assert MediaPolicy.transcoded?("post_video")
    refute MediaPolicy.transcoded?("post_photo")
    assert MediaPolicy.post_purpose("gif") == "post_gif"
    assert MediaPolicy.post_purpose("image") == "post_photo"
    assert MediaPolicy.post_purpose("sticker") == nil

    assert {:ok, %{relative_key: "media/posts/a/original.gif"}} =
             MediaPolicy.allocate("post_gif", "image/gif", 1_000, "a")

    assert {:error, :media_too_large} =
             MediaPolicy.allocate("post_gif", "image/gif", 15 * 1_024 * 1_024 + 1, "a")

    assert {:ok, "image/gif"} = MediaPolicy.validate_upload("post_gif", "image/gif", 10)

    assert {:error, :invalid_media_type} =
             MediaPolicy.validate_upload("post_gif", "image/png", 10)

    assert %{audio: false} = MediaPolicy.video_spec("gif", 3_000)
    assert %{audio: true, max_duration_ms: 600_000} = MediaPolicy.video_spec("video", 3_000)
  end

  test "a transcode may run longer the longer the clip, and the job outlasts it" do
    short = MediaPolicy.transcode_timeout_ms(10_000)
    long = MediaPolicy.transcode_timeout_ms(600_000)
    assert short < long
    assert long >= 600_000 * 2
    assert MediaPolicy.transcode_timeout_ms(nil) == long
    assert MediaPolicy.transcode_timeout_ms(5_000_000) == long
    assert MediaPolicy.max_processing_ms() > long
  end

  test "audio: one AAC track of at most ten minutes, recorded or picked (ADR-1070)" do
    assert "post_audio" in MediaPolicy.post_purposes()
    assert MediaPolicy.kind("post_audio") == "audio"
    assert MediaPolicy.transcoded?("post_audio")
    assert MediaPolicy.max_duration_ms("post_audio") == 600_000
    assert MediaPolicy.max_duration_ms("post_photo") == nil

    assert {:ok, %{relative_key: key}} =
             MediaPolicy.allocate("post_audio", "audio/webm", 1_000, "abc")

    assert key == "media/posts/abc/original.webm"
    # The browser's recorder writes WebM/MP4 containers.
    assert {:ok, "video/webm"} = MediaPolicy.validate_upload("post_audio", "video/webm", 10)
    assert {:ok, "audio/mpeg"} = MediaPolicy.validate_upload("post_audio", "audio/mpeg", 10)

    assert {:error, :invalid_media_type} =
             MediaPolicy.validate_upload("post_audio", "image/jpeg", 10)

    assert {:error, :invalid_media_type} =
             MediaPolicy.validate_upload("post_video", "audio/mpeg", 10)

    assert :ok = MediaPolicy.validate_audio(%{has_audio: true, duration_ms: 600_000})

    assert {:error, :audio_too_long} =
             MediaPolicy.validate_audio(%{has_audio: true, duration_ms: 601_000})

    assert {:error, :media_unreadable} =
             MediaPolicy.validate_audio(%{has_audio: false, duration_ms: 1_000})

    assert MediaPolicy.rejection?(:audio_too_long)
    assert %{bitrate: "128k", timeout_ms: timeout} = MediaPolicy.audio_spec(60_000)
    assert timeout == MediaPolicy.transcode_timeout_ms(60_000)
  end

  test "files: PDFs up to 25 MB kept as uploaded, under a clean name (ADR-1070)" do
    assert MediaPolicy.processing("post_file") == :verify
    assert MediaPolicy.content_types("post_file") == ["application/pdf"]
    assert MediaPolicy.max_bytes("post_file") == 25 * 1_024 * 1_024

    assert {:error, :media_too_large} =
             MediaPolicy.allocate("post_file", "application/pdf", 26 * 1_024 * 1_024, "abc")

    assert MediaPolicy.file_name("post_file", "/tmp/x/Πρόγραμμα.PDF") == "Πρόγραμμα.pdf"
    assert MediaPolicy.file_name("post_file", "C:\\a\\\"wod\"\u0007.pdf") == "wod.pdf"
    assert MediaPolicy.file_name("post_file", "notes") == "notes.pdf"
    assert MediaPolicy.file_name("post_file", "   ") == "document.pdf"
    assert MediaPolicy.file_name("post_file", nil) == "document.pdf"
    assert String.length(MediaPolicy.file_name("post_file", String.duplicate("α", 300))) == 120
    assert MediaPolicy.file_name("post_photo", "a.jpg") == nil
    assert MediaPolicy.file_name("nope", "a.pdf") == nil
  end

  test "message files: safe documents up to 25 MB (ADR-1090)" do
    assert MediaPolicy.processing("message_file") == :verify
    assert MediaPolicy.max_bytes("message_file") == 25 * 1_024 * 1_024
    types = MediaPolicy.content_types("message_file")
    assert "application/pdf" in types
    assert "text/csv" in types

    refute Enum.any?(
             types,
             &String.contains?(&1, ["zip", "html", "svg", "javascript", "x-msdownload"])
           )

    assert "message_file" in MediaPolicy.message_purposes()
    assert "post_photo" in MediaPolicy.message_purposes()
    refute "post_audio" in MediaPolicy.message_purposes()
    assert MediaPolicy.message_purpose("file") == "message_file"

    # A ZIP is only ever a package that the entries decide.
    assert {:ok, "application/zip"} =
             MediaPolicy.validate_upload("message_file", "application/zip", 1_000)

    assert MediaPolicy.package?("application/zip")
    assert MediaPolicy.stored_type("text/csv", "text/plain") == "text/csv"
    assert MediaPolicy.stored_type("application/pdf", "text/plain") == "text/plain"

    assert MediaPolicy.inline?("application/pdf")

    refute MediaPolicy.inline?(
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
           )

    docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    assert MediaPolicy.file_name("message_file", "Πρόγραμμα.DOCX", docx) == "Πρόγραμμα.docx"
    assert MediaPolicy.file_name("message_file", "kg.csv", "text/csv") == "kg.csv"

    assert MediaPolicy.file_name("message_file", "a.b+c (1).pdf", "application/pdf") ==
             "a.b+c (1).pdf"
  end

  test "videos may be up to 2 GB (ADR-1070)" do
    assert MediaPolicy.max_bytes("post_video") == 2_048 * 1_024 * 1_024
    assert "application/pdf" in MediaPolicy.post_content_types()
    assert "audio/webm" in MediaPolicy.post_content_types()
  end
end
