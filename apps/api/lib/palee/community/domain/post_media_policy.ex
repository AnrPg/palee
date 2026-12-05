defmodule Palee.Community.Domain.PostMediaPolicy do
  @moduledoc """
  Photos, videos, GIFs, audio and PDF files in posts (ADR-157, ADR-1070).
  Pure.

  - A post carries up to twenty media items, of any kind and in any mix
    (ADR-1070; before it, ten photos or one video). The visual kinds show in
    its carousel; audio and files are listed below it.
  - A post may be published while its media are still processing. Until all
    of them are ready only its author sees it, marked «επεξεργάζεται»; a post
    with a media item that could not be processed is `failed` and stays with
    its author. Once processed, every photo shows: there is no automatic
    check, safety rests on reports (ADR-143).
  """

  @max_items 20
  # Per kind, the most of that kind in one post; a kind not listed is only
  # bounded by `@max_items` (ADR-1070: photos, videos and GIFs mix freely).
  @per_kind %{}
  @visual_kinds ~w(image video gif)
  @kinds @visual_kinds ++ ~w(audio file)
  @statuses ~w(ready processing failed)

  @doc "The most media items one post may carry, of every kind together."
  def max_items, do: @max_items

  @doc "The kinds a post may carry; the visual ones show in its carousel."
  def kinds, do: @kinds
  def visual_kinds, do: @visual_kinds

  @doc "The most items of `kind` one post may carry."
  def max_of(kind) when kind in @kinds, do: Map.get(@per_kind, kind, @max_items)

  def statuses, do: @statuses

  @doc "Whether media of these kinds, in order, may form one post."
  def compose([]), do: :ok

  def compose(kinds) when is_list(kinds) do
    counts = Enum.frequencies(kinds)

    cond do
      Enum.any?(Map.keys(counts), &(&1 not in @kinds)) -> {:error, :invalid_media}
      length(kinds) > @max_items -> {:error, :too_many_media}
      Enum.any?(counts, fn {kind, count} -> count > max_of(kind) end) -> {:error, :too_many_media}
      true -> :ok
    end
  end

  def compose(_kinds), do: {:error, :invalid_media}

  @doc """
  A post's media status from the status of each of its media (`pending`,
  `processing`, `ready`, `rejected`, or `missing` when it is gone).
  """
  def status([]), do: "ready"

  def status(states) when is_list(states) do
    cond do
      Enum.any?(states, &(&1 in ["rejected", "missing"])) -> "failed"
      Enum.any?(states, &(&1 != "ready")) -> "processing"
      true -> "ready"
    end
  end

  @doc "Who sees a post with media: everyone once it is ready, its author always."
  def visible?(%{media_status: "ready"}, _viewer_id), do: true
  def visible?(%{media_status: nil}, _viewer_id), do: true

  def visible?(%{author_id: author_id}, viewer_id) when is_binary(viewer_id),
    do: author_id == viewer_id

  def visible?(_post, _viewer_id), do: false
end
