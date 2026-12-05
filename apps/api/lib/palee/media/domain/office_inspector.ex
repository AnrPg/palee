defmodule Palee.Media.Domain.OfficeInspector do
  @moduledoc """
  ADR-1090: what a ZIP upload really is, from its entry names (and the
  OpenDocument `mimetype` entry). An Office (OOXML) document or an
  OpenDocument file passes; anything else in a ZIP (an APK, a JAR, an
  archive of whatever) does not, and neither does a package with macros.
  Pure: the caller lists the entries and reads `mimetype`.
  """

  @max_entries 10_000

  @ooxml [
    {"word/document.xml",
     "application/vnd.openxmlformats-officedocument.wordprocessingml.document"},
    {"xl/workbook.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"},
    {"ppt/presentation.xml",
     "application/vnd.openxmlformats-officedocument.presentationml.presentation"}
  ]

  @odf ~w(application/vnd.oasis.opendocument.text
          application/vnd.oasis.opendocument.spreadsheet
          application/vnd.oasis.opendocument.presentation)

  # Entries that mean code: macros, Android or Java packages, executables.
  @code ~r{(^|/)(vbaProject\.bin|AndroidManifest\.xml|classes\.dex|META-INF/MANIFEST\.MF)$|\.(exe|dll|so|dylib|jar|apk|bat|cmd|ps1|vbs|js|sh)$}i

  @doc """
  The content type of a package with these entry names; `mimetype` is the
  content of its `mimetype` entry (OpenDocument), or nil.
  """
  @spec package_type([String.t()], String.t() | nil) :: {:ok, String.t()} | {:error, atom()}
  def package_type(entries, mimetype \\ nil)

  def package_type(entries, mimetype) when is_list(entries) do
    cond do
      entries == [] or length(entries) > @max_entries -> {:error, :invalid_media_type}
      Enum.any?(entries, &Regex.match?(@code, &1)) -> {:error, :invalid_media_type}
      "[Content_Types].xml" in entries -> ooxml(entries)
      is_binary(mimetype) and String.trim(mimetype) in @odf -> {:ok, String.trim(mimetype)}
      true -> {:error, :invalid_media_type}
    end
  end

  def package_type(_entries, _mimetype), do: {:error, :invalid_media_type}

  defp ooxml(entries) do
    case Enum.find(@ooxml, fn {part, _type} -> part in entries end) do
      {_part, type} -> {:ok, type}
      nil -> {:error, :invalid_media_type}
    end
  end
end
