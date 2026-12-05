defmodule Palee.Media.Domain.OfficeInspectorTest do
  use ExUnit.Case, async: true

  alias Palee.Media.Domain.OfficeInspector

  @docx "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
  @xlsx "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  @pptx "application/vnd.openxmlformats-officedocument.presentationml.presentation"
  @ods "application/vnd.oasis.opendocument.spreadsheet"

  test "names Office documents by their main part" do
    assert {:ok, @docx} =
             OfficeInspector.package_type(["[Content_Types].xml", "word/document.xml"])

    assert {:ok, @xlsx} = OfficeInspector.package_type(["[Content_Types].xml", "xl/workbook.xml"])

    assert {:ok, @pptx} =
             OfficeInspector.package_type(["[Content_Types].xml", "ppt/presentation.xml"])
  end

  test "names OpenDocument files by their mimetype entry" do
    assert {:ok, @ods} = OfficeInspector.package_type(["mimetype", "content.xml"], @ods <> "\n")
  end

  test "refuses macros, apps and other archives" do
    assert {:error, :invalid_media_type} =
             OfficeInspector.package_type([
               "[Content_Types].xml",
               "word/document.xml",
               "word/vbaProject.bin"
             ])

    assert {:error, :invalid_media_type} =
             OfficeInspector.package_type(["AndroidManifest.xml", "classes.dex"])

    assert {:error, :invalid_media_type} =
             OfficeInspector.package_type(["META-INF/MANIFEST.MF", "a.class"])

    assert {:error, :invalid_media_type} =
             OfficeInspector.package_type(["photos/a.jpg", "run.exe"])

    assert {:error, :invalid_media_type} = OfficeInspector.package_type(["notes.txt"])

    assert {:error, :invalid_media_type} =
             OfficeInspector.package_type(["mimetype"], "application/epub+zip")

    assert {:error, :invalid_media_type} = OfficeInspector.package_type([])
  end
end
