defmodule Palee.MessageAttachments.Domain.AttachmentPolicy do
  @moduledoc """
  ADR-1090: what one message (a person conversation's or a box thread's)
  may carry besides its text, and the snapshot it keeps of each piece.

  - Uploads (photos, videos, GIFs, files) are Media; the message keeps one
    entry per upload (`upload_entry/1` is built by the caller from Media),
    refreshed while they process.
  - A location is data: where, how sure, a name, and for a live location
    until when it is shared. Only its author moves it or stops it.

  Entries are maps with string keys, stored as JSON in the message row.
  """

  @max_items 10
  @upload_kinds ~w(image video gif file)
  @modes ~w(current pinned live)
  @live_minutes [15, 60, 480]
  @max_label 120
  @max_accuracy_m 100_000

  def max_items, do: @max_items
  def upload_kinds, do: @upload_kinds
  def location_modes, do: @modes
  def live_minutes, do: @live_minutes
  def max_label, do: @max_label

  @doc """
  Whether a message may carry uploads of these kinds and `locations`
  locations (0 or 1): at most #{@max_items} in all, known kinds only.
  """
  @spec compose([String.t()], non_neg_integer()) ::
          :ok | {:error, :too_many_attachments | :invalid_attachments}
  def compose(kinds, locations) when is_list(kinds) and locations in [0, 1] do
    cond do
      Enum.any?(kinds, &(&1 not in @upload_kinds)) -> {:error, :invalid_attachments}
      length(kinds) + locations > @max_items -> {:error, :too_many_attachments}
      true -> :ok
    end
  end

  def compose(_kinds, _locations), do: {:error, :invalid_attachments}

  @doc """
  A message body: trimmed, at most `max` characters; empty only when the
  message carries attachments.
  """
  @spec body(term(), boolean(), pos_integer()) ::
          {:ok, String.t()} | {:error, :invalid_body | :body_too_long}
  def body(nil, true, _max), do: {:ok, ""}

  def body(body, has_attachments?, max) when is_binary(body) do
    body = String.trim(body)

    cond do
      body == "" and not has_attachments? -> {:error, :invalid_body}
      String.length(body) > max -> {:error, :body_too_long}
      true -> {:ok, body}
    end
  end

  def body(_body, _has_attachments?, _max), do: {:error, :invalid_body}

  @doc """
  A location entry from what the client sent: `mode` (current, pinned,
  live), `lat`, `lng`, optional `accuracy_m` and `label`, and
  `live_minutes` (#{Enum.join(@live_minutes, ", ")}) for a live one.
  """
  @spec location(map(), DateTime.t()) :: {:ok, map()} | {:error, :invalid_message_location}
  def location(params, %DateTime{} = now) when is_map(params) do
    with mode when mode in @modes <- get(params, "mode"),
         {:ok, lat} <- coordinate(get(params, "lat"), 90),
         {:ok, lng} <- coordinate(get(params, "lng"), 180),
         {:ok, accuracy} <- accuracy(get(params, "accuracy_m")),
         {:ok, label} <- label(get(params, "label")),
         {:ok, live_until} <- live_until(mode, get(params, "live_minutes"), now) do
      {:ok,
       %{
         "kind" => "location",
         "mode" => mode,
         "lat" => lat,
         "lng" => lng,
         "accuracy_m" => accuracy,
         "label" => label,
         "live_until" => live_until && DateTime.to_iso8601(live_until),
         "updated_at" => DateTime.to_iso8601(now)
       }}
    else
      _invalid -> {:error, :invalid_message_location}
    end
  end

  def location(_params, _now), do: {:error, :invalid_message_location}

  @doc "Whether an entry is a live location still being shared at `now`."
  def live?(%{"kind" => "location", "mode" => "live", "live_until" => until}, %DateTime{} = now)
      when is_binary(until) do
    case DateTime.from_iso8601(until) do
      {:ok, until, _offset} -> DateTime.compare(until, now) == :gt
      _invalid -> false
    end
  end

  def live?(_entry, _now), do: false

  @doc "The live location of a message's entries, or nil."
  def live_entry(entries) when is_list(entries),
    do: Enum.find(entries, &match?(%{"kind" => "location", "mode" => "live"}, &1))

  def live_entry(_entries), do: nil

  @doc """
  Moves a live location (its author's newest fix). Refused once it ended.
  """
  @spec move(map(), map(), DateTime.t()) ::
          {:ok, map()} | {:error, :invalid_message_location | :live_location_ended}
  def move(entry, params, now) do
    with true <- live?(entry, now) || {:error, :live_location_ended},
         {:ok, lat} <- coordinate(get(params, "lat"), 90),
         {:ok, lng} <- coordinate(get(params, "lng"), 180),
         {:ok, accuracy} <- accuracy(get(params, "accuracy_m")) do
      {:ok,
       %{
         entry
         | "lat" => lat,
           "lng" => lng,
           "accuracy_m" => accuracy,
           "updated_at" => DateTime.to_iso8601(now)
       }}
    else
      {:error, :live_location_ended} -> {:error, :live_location_ended}
      _invalid -> {:error, :invalid_message_location}
    end
  end

  @doc "Stops a live location now (it keeps its last place). Stopping twice is fine."
  @spec stop(map(), DateTime.t()) :: map()
  def stop(entry, now) do
    if live?(entry, now),
      do: %{
        entry
        | "live_until" => DateTime.to_iso8601(now),
          "updated_at" => DateTime.to_iso8601(now)
      },
      else: entry
  end

  @doc "Replaces the live location among a message's entries."
  def put_live(entries, live) do
    Enum.map(entries, fn
      %{"kind" => "location", "mode" => "live"} -> live
      other -> other
    end)
  end

  @doc """
  The state of a message's attachments: `processing` while any upload is
  still on its way, `failed` once one was rejected or vanished, else
  `ready`. Locations are always ready.
  """
  @spec status([map()]) :: String.t()
  def status(entries) when is_list(entries) do
    states = for %{"status" => status} <- entries, do: status

    cond do
      Enum.any?(states, &(&1 in ["pending", "processing"])) -> "processing"
      Enum.any?(states, &(&1 in ["rejected", "missing"])) -> "failed"
      true -> "ready"
    end
  end

  def status(_entries), do: "ready"

  @doc "The words of a message's attachments that search finds: file names and place names."
  @spec searchable_text([map()]) :: String.t()
  def searchable_text(entries) when is_list(entries) do
    entries
    |> Enum.flat_map(fn
      %{"kind" => "file", "file_name" => name} when is_binary(name) -> [name]
      %{"kind" => "location", "label" => label} when is_binary(label) -> [label]
      _other -> []
    end)
    |> Enum.join(" ")
  end

  def searchable_text(_entries), do: ""

  @doc "Upload ids of the entries, in order."
  def upload_ids(entries) when is_list(entries),
    do: for(%{"id" => id, "kind" => kind} <- entries, kind in @upload_kinds, do: id)

  def upload_ids(_entries), do: []

  defp get(params, key), do: Map.get(params, key)

  defp coordinate(value, bound) when is_integer(value), do: coordinate(value * 1.0, bound)

  defp coordinate(value, bound) when is_float(value) and value >= -bound and value <= bound,
    do: {:ok, Float.round(value, 6)}

  defp coordinate(value, bound) when is_binary(value) do
    case Float.parse(value) do
      {number, ""} -> coordinate(number, bound)
      _invalid -> :error
    end
  end

  defp coordinate(_value, _bound), do: :error

  defp accuracy(nil), do: {:ok, nil}
  defp accuracy(value) when is_integer(value), do: accuracy(value * 1.0)

  defp accuracy(value) when is_float(value) and value >= 0 and value <= @max_accuracy_m,
    do: {:ok, round(value)}

  defp accuracy(_value), do: :error

  defp label(nil), do: {:ok, nil}

  defp label(value) when is_binary(value) do
    label = value |> String.replace(~r/[\p{Cc}\p{Cf}]/u, " ") |> String.split() |> Enum.join(" ")

    cond do
      label == "" -> {:ok, nil}
      String.length(label) > @max_label -> :error
      true -> {:ok, label}
    end
  end

  defp label(_value), do: :error

  defp live_until("live", minutes, now) when minutes in @live_minutes,
    do: {:ok, DateTime.add(now, minutes * 60, :second)}

  defp live_until("live", minutes, now) when is_binary(minutes) do
    case Integer.parse(minutes) do
      {number, ""} -> live_until("live", number, now)
      _invalid -> :error
    end
  end

  defp live_until("live", _minutes, _now), do: :error
  defp live_until(_mode, _minutes, _now), do: {:ok, nil}
end
