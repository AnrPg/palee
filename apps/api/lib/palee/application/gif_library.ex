defmodule Palee.Application.GifLibrary do
  @moduledoc """
  The GIF library compose may search (ADR-1070): GIPHY, when this server has
  an API key (`GIPHY_API_KEY`).

  GIPHY's terms forbid caching, storing or proxying its media, so the server
  never touches it: it hands the browser the key and the rules (rating `g`,
  attribution), the browser searches GIPHY and loads the GIFs itself, and a
  post keeps only `"giphy:<id>"` (`PostMediaRef`).
  """

  @rating "g"

  @doc "Whether posts may carry references to `provider`'s GIFs on this server."
  def enabled?("giphy"), do: is_binary(api_key())
  def enabled?(_provider), do: false

  @doc "What the browser needs to search and show the library's GIFs, or nil when there is none."
  def client_config do
    case api_key() do
      key when is_binary(key) -> %{provider: "giphy", api_key: key, rating: @rating}
      nil -> nil
    end
  end

  defp api_key do
    case :palee |> Application.get_env(:giphy, []) |> Keyword.get(:api_key) do
      key when is_binary(key) and key != "" -> key
      _missing -> nil
    end
  end
end
