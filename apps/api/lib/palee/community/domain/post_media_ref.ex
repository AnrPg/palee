defmodule Palee.Community.Domain.PostMediaRef do
  @moduledoc """
  What one item of a new post's `media_ids` names (ADR-1070). Pure.

  - An upload of the author's own: its UUID (ADR-157).
  - A GIF from a provider's library, as `"<provider>:<id>"`: `giphy` (its
    GIF id) or `klipy` (its GIF slug). The providers' terms forbid storing or
    proxying their media, so the post keeps only the reference; readers'
    browsers load the GIF from the provider and show its attribution.

  A provider is one entry in `@providers`: the kind its items are and the
  shape of their ids.
  """

  @providers %{
    "giphy" => %{kind: "gif", id: ~r/\A[A-Za-z0-9]{1,64}\z/},
    "klipy" => %{kind: "gif", id: ~r/\A[A-Za-z0-9][A-Za-z0-9_-]{0,127}\z/}
  }
  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  @type t :: {:upload, String.t()} | {:external, String.t(), String.t()}

  def providers, do: @providers |> Map.keys() |> Enum.sort()

  @doc "Parses one item: `{:ok, {:upload, id}}`, `{:ok, {:external, provider, id}}` or an error."
  @spec parse(term()) :: {:ok, t()} | {:error, :invalid_media}
  def parse(value) when is_binary(value) do
    cond do
      Regex.match?(@uuid, value) -> {:ok, {:upload, String.downcase(value)}}
      true -> external(String.split(value, ":", parts: 2))
    end
  end

  def parse(_value), do: {:error, :invalid_media}

  defp external([provider, id]) do
    with %{id: pattern} <- Map.get(@providers, provider),
         true <- Regex.match?(pattern, id) do
      {:ok, {:external, provider, id}}
    else
      _invalid -> {:error, :invalid_media}
    end
  end

  defp external(_parts), do: {:error, :invalid_media}

  @doc "The wire form of a reference, as `media_ids` and the post's snapshot carry it."
  def encode({:upload, id}), do: id
  def encode({:external, provider, id}), do: provider <> ":" <> id

  @doc "The kind of media an external reference is (`gif` for GIPHY and KLIPY)."
  def kind({:external, provider, _id}),
    do: @providers |> Map.fetch!(provider) |> Map.fetch!(:kind)

  @doc """
  The snapshot entry a post keeps of an external reference: ready at once,
  with no stored object and no URL (readers resolve it from the provider).
  """
  def entry({:external, provider, id} = ref) do
    %{
      "id" => encode(ref),
      "kind" => kind(ref),
      "status" => "ready",
      "source" => provider,
      "external_id" => id
    }
  end

  @doc "Whether a snapshot entry is an external reference (it has no upload behind it)."
  def external_entry?(entry) when is_map(entry),
    do: is_binary(Map.get(entry, "source") || Map.get(entry, :source))

  def external_entry?(_entry), do: false
end
