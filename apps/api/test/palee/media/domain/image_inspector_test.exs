defmodule Palee.Media.Domain.ImageInspectorTest do
  use ExUnit.Case, async: true

  import Palee.TestSupport.ImageFixtures

  alias Palee.Media.Domain.ImageInspector

  test "reads a clean JPEG's dimensions" do
    assert {:ok, %{content_type: "image/jpeg", width: 1600, height: 1200}} =
             ImageInspector.inspect_image(jpeg(1600, 1200))
  end

  test "refuses a JPEG that still carries EXIF" do
    assert {:error, :media_has_metadata} =
             ImageInspector.inspect_image(jpeg(800, 600, [exif_segment()]))
  end

  test "refuses a JPEG whose segments run past the probe" do
    head = jpeg(800, 600)
    assert {:error, :media_unreadable} = ImageInspector.inspect_image(binary_part(head, 0, 12))
  end

  test "reads simple WebP (lossy and lossless) and refuses extended WebP" do
    assert {:ok, %{content_type: "image/webp", width: 1024, height: 768}} =
             ImageInspector.inspect_image(webp_lossy(1024, 768))

    assert {:ok, %{content_type: "image/webp", width: 640, height: 480}} =
             ImageInspector.inspect_image(webp_lossless(640, 480))

    assert {:error, :media_has_metadata} = ImageInspector.inspect_image(webp_extended())
  end

  test "refuses anything else" do
    assert {:error, :invalid_media_type} = ImageInspector.inspect_image(<<0x89, "PNG">>)
    assert {:error, :invalid_media_type} = ImageInspector.inspect_image("<svg/>")
  end

  describe "sniff/1 (ADR-157)" do
    test "names the real type of what a phone uploads" do
      assert {:ok, "image/jpeg"} = ImageInspector.sniff(jpeg(10, 10, [exif_segment()]))
      assert {:ok, "image/png"} = ImageInspector.sniff(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, 0>>)
      assert {:ok, "image/webp"} = ImageInspector.sniff(webp_extended())
      assert {:ok, "image/gif"} = ImageInspector.sniff("GIF89a" <> <<1, 0, 1, 0>>)
      assert {:ok, "image/gif"} = ImageInspector.sniff("GIF87a" <> <<1, 0, 1, 0>>)
      # An unknown GIF version is not an image (only a message file takes text).
      assert {:ok, "text/plain"} = ImageInspector.sniff("GIF88a")
      assert {:ok, "image/heic"} = ImageInspector.sniff(<<0, 0, 0, 24, "ftypheic", 0, 0>>)
      assert {:ok, "image/heif"} = ImageInspector.sniff(<<0, 0, 0, 24, "ftypmif1", 0, 0>>)
      assert {:ok, "video/quicktime"} = ImageInspector.sniff(<<0, 0, 0, 20, "ftypqt  ", 0>>)
      assert {:ok, "video/mp4"} = ImageInspector.sniff(<<0, 0, 0, 32, "ftypisom", 0>>)
      assert {:ok, "video/mp4"} = ImageInspector.sniff(<<0, 0, 0, 32, "ftypM4V ", 0>>)
      assert {:ok, "video/webm"} = ImageInspector.sniff(<<0x1A, 0x45, 0xDF, 0xA3, 0>>)
    end

    test "names audio files and PDFs (ADR-1070)" do
      assert {:ok, "audio/mpeg"} = ImageInspector.sniff("ID3" <> <<4, 0, 0>>)
      assert {:ok, "audio/mpeg"} = ImageInspector.sniff(<<0xFF, 0xFB, 0x90, 0x64>>)
      assert {:ok, "audio/aac"} = ImageInspector.sniff(<<0xFF, 0xF1, 0x50, 0x80>>)
      assert {:ok, "audio/ogg"} = ImageInspector.sniff("OggS" <> <<0, 2>>)
      assert {:ok, "audio/wav"} = ImageInspector.sniff("RIFF" <> <<36, 0, 0, 0>> <> "WAVEfmt ")
      assert {:ok, "audio/mp4"} = ImageInspector.sniff(<<0, 0, 0, 32, "ftypM4A ", 0>>)
      assert {:ok, "application/pdf"} = ImageInspector.sniff("%PDF-1.7\n")
      # A JPEG is never taken for an MPEG frame.
      assert {:ok, "image/jpeg"} = ImageInspector.sniff(<<0xFF, 0xD8, 0xFF, 0xE0>>)
    end

    test "names packages and plain text (ADR-1090)" do
      assert {:ok, "application/zip"} = ImageInspector.sniff("PK\x03\x04 docx")
      assert {:ok, "text/plain"} = ImageInspector.sniff("Γεια σου, WOD 21-15-9\n")
      assert {:ok, "text/plain"} = ImageInspector.sniff("\uFEFFname;kg\r\nΆννα;60\r\n")
      # A Greek letter cut in two at the end of the probe.
      assert {:ok, "text/plain"} = ImageInspector.sniff("abc" <> <<0xCE>>)
      assert {:error, :invalid_media_type} = ImageInspector.sniff("abc\0def")
      assert {:error, :invalid_media_type} = ImageInspector.sniff("  <html><script>")
      assert {:error, :invalid_media_type} = ImageInspector.sniff("\uFEFF<?xml version")
    end

    test "refuses anything else" do
      assert {:error, :invalid_media_type} = ImageInspector.sniff("<svg xmlns=...>")
      assert {:error, :invalid_media_type} = ImageInspector.sniff(<<0, 0, 0, 24, "ftypavif">>)
      assert {:error, :invalid_media_type} = ImageInspector.sniff("BM6\0\0\0")
      assert {:error, :invalid_media_type} = ImageInspector.sniff(<<0, 1, 2, 3>>)
    end
  end
end
