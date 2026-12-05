defmodule Palee.Application.GifLibrary do
  @moduledoc """
  The GIF libraries compose may search (ADR-1070, ADR-1075): GIPHY when this
  server has `GIPHY_API_KEY`, KLIPY when it has `KLIPY_API_KEY`. KLIPY is
  offered twice: as itself, and as «Ελληνικά», the same library asked for
  results for Greece (`locale: "gr"`), since no Greek GIF library has an API
  and GIPHY has no Greek.

  Both providers' terms forbid caching, storing or proxying their media, so
  the server never touches it: it hands the browser each library's public
  key, the content rating (one MPA-style rating, `pg-13`, that the browser
  turns into the provider's own parameter) and the locale; the browser
  searches the provider and loads the GIFs itself, and a post keeps only
  `"<provider>:<id>"` (`PostMediaRef`).

  A library is one entry of `libraries/0`; a provider is one `api_key/1`
  clause, one `PostMediaRef` entry and one web adapter.
  """

  @rating "pg-13"

  @typedoc "One searchable library, as the browser gets it."
  @type library :: %{
          id: String.t(),
          provider: String.t(),
          api_key: String.t(),
          rating: String.t(),
          locale: String.t() | nil
        }

  @doc "The content rating every library is searched with (ANR, 2026-12-05)."
  def rating, do: @rating

  @doc "Whether posts may carry references to `provider`'s GIFs on this server."
  def enabled?(provider) when is_binary(provider), do: is_binary(api_key(provider))
  def enabled?(_provider), do: false

  @doc "The libraries this server offers, in the order compose shows them (none without keys)."
  @spec libraries() :: [library()]
  def libraries do
    [
      library("giphy", "giphy", nil),
      library("klipy", "klipy", nil),
      library("klipy_gr", "klipy", "gr")
    ]
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  The GIPHY library alone, or nil: `gif_search`, kept for clients older than
  ADR-1075 (they know only GIPHY).
  """
  def client_config do
    case Enum.find(libraries(), &(&1.provider == "giphy")) do
      nil -> nil
      library -> Map.take(library, [:provider, :api_key, :rating])
    end
  end

  defp library(id, provider, locale) do
    case api_key(provider) do
      nil -> nil
      key -> %{id: id, provider: provider, api_key: key, rating: @rating, locale: locale}
    end
  end

  defp api_key("giphy"), do: configured(:giphy)
  defp api_key("klipy"), do: configured(:klipy)
  defp api_key(_provider), do: nil

  defp configured(name) do
    case :palee |> Application.get_env(name, []) |> Keyword.get(:api_key) do
      key when is_binary(key) and key != "" -> key
      _missing -> nil
    end
  end
end
