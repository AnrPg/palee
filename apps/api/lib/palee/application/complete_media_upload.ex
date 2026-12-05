defmodule Palee.Application.CompleteMediaUpload do
  @moduledoc """
  ADR-148: verifies an uploaded object and marks its media `ready`. The
  stored bytes decide, not the client: real type and dimensions are read from
  the object's leading bytes, and an image that still carries metadata
  (EXIF, XMP, IPTC) is refused. A refused object is deleted with its row.

  ADR-157: a post photo or video is checked the same way for type and size
  (it may still carry metadata), then moves to `processing` and is handed to
  `ProcessMedia`, which strips it and builds its renditions in the
  background. The answer shows the media as it is then.

  ADR-1070: a post file (PDF) is checked for type and size and becomes
  `ready` as it was uploaded; the stored object is what readers open.
  """

  alias Palee.Application.{MediaStorage, MediaUrls, ProcessMedia}
  alias Palee.Media

  def call(context, purpose, media_id) do
    scope = Media.scope(purpose)

    with %{status: status, purpose: ^purpose} = media <-
           Media.get(context, scope, media_id) || :missing,
         :pending <- if(status == "pending", do: :pending, else: {:done, media}),
         owner = MediaStorage.owner(context, scope),
         {:ok, media} <- complete(Media.processing(purpose), context, owner, media) do
      {:ok, MediaUrls.present(context, media)}
    else
      {:done, media} -> {:ok, MediaUrls.present(context, media)}
      {:error, reason} -> {:error, reason}
      _missing -> {:error, :media_not_found}
    end
  end

  defp complete(:inspect, context, owner, media) do
    with {:ok, inspected, byte_size} <- verify(owner, media) do
      Media.mark_ready(context, media.scope, media.id, %{
        byte_size: byte_size,
        width: inspected.width,
        height: inspected.height
      })
    end
  end

  defp complete(:server, context, owner, media) do
    with {:ok, content_type, byte_size} <- verify_upload(owner, media),
         {:ok, processing} <-
           Media.mark_processing(context, media.scope, media.id, %{
             byte_size: byte_size,
             content_type: content_type
           }) do
      :ok = ProcessMedia.enqueue(context, processing.id)
      {:ok, Media.get(context, media.scope, media.id) || processing}
    end
  end

  defp complete(:verify, context, owner, media) do
    with {:ok, sniffed, byte_size} <- verify_upload(owner, media),
         {:ok, content_type} <- stored_type(owner, media, sniffed) do
      Media.mark_ready(context, media.scope, media.id, %{
        byte_size: byte_size,
        width: nil,
        height: nil,
        content_type: content_type,
        file_name: renamed(media, content_type),
        variants: %{
          "file" => %{
            "key" => media.object_key,
            "content_type" => content_type,
            "bytes" => byte_size
          }
        }
      })
    end
  end

  # ADR-1090: a ZIP is what its entries say (an Office or OpenDocument
  # file) or nothing; text keeps the declared CSV.
  defp stored_type(owner, media, sniffed) do
    if Media.package?(sniffed) do
      case package_type(owner, media) do
        {:ok, content_type} -> {:ok, content_type}
        {:error, :media_storage_unavailable} -> {:error, :media_storage_unavailable}
        {:error, reason} -> reject(owner, media, reason)
      end
    else
      {:ok, Media.stored_type(media.content_type, sniffed)}
    end
  end

  defp package_type(owner, media) do
    path = Path.join(System.tmp_dir!(), "palee-package-#{media.id}.zip")

    try do
      with :ok <- download(owner, media, path),
           {:ok, entries} <- zip_entries(path) do
        Media.package_type(entries, zip_mimetype(path, entries))
      end
    after
      File.rm(path)
    end
  end

  defp download(owner, media, path) do
    case MediaStorage.download(owner, Media.bucket(media.purpose), media.object_key, path) do
      :ok -> :ok
      {:error, _reason} -> {:error, :media_storage_unavailable}
    end
  end

  defp zip_entries(path) do
    case :zip.list_dir(String.to_charlist(path)) do
      {:ok, [_comment | files]} ->
        {:ok,
         for({:zip_file, name, _info, _comment, _offset, _size} <- files, do: to_string(name))}

      _error ->
        {:error, :invalid_media_type}
    end
  end

  # OpenDocument names its kind in a small stored `mimetype` entry.
  defp zip_mimetype(path, entries) do
    with true <- "mimetype" in entries,
         {:ok, [{_name, content}]} <-
           :zip.extract(String.to_charlist(path), [:memory, {:file_list, [~c"mimetype"]}]),
         true <- byte_size(content) <= 128 do
      content
    else
      _other -> nil
    end
  end

  # The name ends in the extension of what the file turned out to be.
  defp renamed(%{file_name: name, purpose: purpose}, content_type) when is_binary(name) do
    Media.file_name(purpose, Path.rootname(name), content_type)
  end

  defp renamed(_media, _content_type), do: nil

  defp verify(owner, media) do
    with {:ok, %{head: head, byte_size: byte_size}} <- probe(owner, media) do
      with {:ok, inspected} <- Media.inspect_image(head),
           :ok <- Media.validate_stored(media.content_type, inspected, byte_size) do
        {:ok, inspected, byte_size}
      else
        {:error, reason} -> reject(owner, media, reason)
      end
    end
  end

  defp verify_upload(owner, media) do
    with {:ok, %{head: head, byte_size: byte_size}} <- probe(owner, media) do
      with {:ok, sniffed} <- Media.sniff(head),
           {:ok, content_type} <- Media.validate_upload(media.purpose, sniffed, byte_size) do
        {:ok, content_type, byte_size}
      else
        {:error, reason} -> reject(owner, media, reason)
      end
    end
  end

  defp probe(owner, media) do
    case MediaStorage.probe(
           owner,
           Media.bucket(media.purpose),
           media.object_key,
           Media.probe_bytes()
         ) do
      {:ok, %{head: _head, byte_size: _size} = probe} -> {:ok, probe}
      {:error, :not_found} -> {:error, :media_upload_missing}
      {:error, _reason} -> {:error, :media_storage_unavailable}
    end
  end

  defp reject(owner, media, reason) do
    bucket = Media.bucket(media.purpose)
    MediaStorage.delete(owner, [%{bucket: bucket, key: media.object_key}])
    Media.delete(owner_context(owner), Media.scope(media.purpose), [media.id])
    {:error, reason}
  end

  defp owner_context({:tenant, organization_id}), do: %{organization_id: organization_id}
  defp owner_context({:account, user_id}), do: %{user_id: user_id}
end
