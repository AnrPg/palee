defmodule Palee.Application.RequestMediaUpload do
  @moduledoc """
  ADR-148: reserves a media row and issues a presigned PUT for it. The
  browser uploads straight to object storage, then calls
  `CompleteMediaUpload` with the returned `media_id`. Who may upload which
  purpose is decided by the caller's use case (`authorize` below).

  ADR-157: anyone signed in uploads photos, videos and GIFs (ADR-1070) for their posts, one
  upload per file, as soon as it is picked. They are the person's own media
  (their account scope), so the compose may still change its destination.
  A quota guard caps open uploads and stored bytes per person, and a video
  is refused up front when this server cannot transcode one.
  """

  alias Palee.Application.{MediaStorage, MediaTools}
  alias Palee.{Media, Organizations}

  @expires_in 900

  def call(context, purpose, params, now \\ DateTime.utc_now()) when is_map(params) do
    with :ok <- authorize(context, purpose), do: reserve(context, purpose, params, now)
  end

  @doc """
  Reserves an upload the caller has already authorized (ADR-158: a body
  photo, once the person's consent is checked by `BodyPhotos`).
  """
  def reserve(context, purpose, params, now \\ DateTime.utc_now()) when is_map(params) do
    content_type = params[:content_type] || params["content_type"]
    byte_size = params[:byte_size] || params["byte_size"]
    file_name = Media.file_name(purpose, params[:file_name] || params["file_name"], content_type)
    id = Ecto.UUID.generate()

    with :ok <- guard(context, purpose, now),
         {:ok, allocation} <- Media.allocate(purpose, content_type, byte_size, id),
         owner = MediaStorage.owner(context, allocation.scope),
         key = MediaStorage.object_key(owner, allocation.relative_key),
         {:ok, upload} <-
           MediaStorage.presigned_upload(owner, allocation.bucket, key, content_type),
         {:ok, media} <-
           Media.create(context, allocation.scope, %{
             id: id,
             purpose: purpose,
             object_key: key,
             content_type: content_type,
             file_name: file_name
           }) do
      {:ok,
       %{
         media_id: media.id,
         upload_url: upload.url,
         required_headers: upload.headers,
         expires_in: @expires_in,
         max_bytes: allocation.max_bytes
       }}
    end
  end

  # A video or GIF needs the transcoder; every upload a person owns (posts,
  # body and meal photos) counts against their quota.
  defp guard(context, purpose, now) do
    cond do
      purpose not in Media.purposes() ->
        :ok

      Media.transcoded?(purpose) and not MediaTools.video_available?() ->
        {:error, :video_unavailable}

      Media.scope(purpose) == :account ->
        quota(context, now)

      true ->
        :ok
    end
  end

  defp quota(context, now) do
    since = DateTime.add(now, -Media.orphan_after_seconds())
    context |> Media.usage(:account, since) |> Media.check_quota()
  end

  # Box photos speak for the gym: staff who manage its settings.
  defp authorize(context, "box_photo") do
    if Organizations.can?(context, :manage_settings),
      do: :ok,
      else: {:error, :forbidden}
  end

  # ADR-190: product photos, by staff who manage the shop.
  defp authorize(context, "shop_product_photo") do
    if Organizations.can?(context, :manage_shop),
      do: :ok,
      else: {:error, :forbidden}
  end

  # ADR-541: programme covers, by whoever writes programmes.
  defp authorize(context, "programme_cover") do
    if Organizations.can?(context, :manage_workouts),
      do: :ok,
      else: {:error, :forbidden}
  end

  # ADR-202: floor plans, by staff who manage the gym's spaces.
  defp authorize(context, "floor_plan") do
    if Organizations.can?(context, :manage_spaces),
      do: :ok,
      else: {:error, :forbidden}
  end

  # ADR-290: room photos and cleaning points, by whoever edits the spaces
  # (owner, admin, front desk); a janitor's "after" photo while cleaning;
  # a photo on a machine's log line, by whoever may write in that log.
  defp authorize(context, "space_photo"),
    do: any_right(context, [:manage_spaces, :edit_space_details])

  defp authorize(context, "cleaning_photo"),
    do: any_right(context, [:manage_spaces, :edit_space_details, :record_cleaning])

  defp authorize(context, "machine_photo"),
    do: any_right(context, [:manage_inventory, :report_inventory])

  # ADR-157, ADR-1070: anyone signed in uploads media for their own posts;
  # ADR-1090: and for their own messages.
  defp authorize(context, purpose) do
    cond do
      purpose not in Media.purposes() -> {:error, :invalid_media_purpose}
      purpose in Media.post_purposes() and is_binary(Map.get(context, :user_id)) -> :ok
      purpose in Media.message_purposes() and is_binary(Map.get(context, :user_id)) -> :ok
      true -> {:error, :forbidden}
    end
  end

  defp any_right(context, capabilities) do
    if Enum.any?(capabilities, &Organizations.can?(context, &1)),
      do: :ok,
      else: {:error, :forbidden}
  end
end
