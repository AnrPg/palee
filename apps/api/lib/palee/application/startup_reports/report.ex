defmodule Palee.Application.StartupReports.Report do
  @moduledoc """
  ADR-881: what a browser tells when the web app could not start (sent by the
  start-up guard, `apps/web/src/lib/startup-guard`). Anyone can send one, so
  every field is optional, bounded and typed here; unknown values are dropped,
  never trusted. Holds no account, address or query string.
  """

  @causes ~w(browser-old browser-unknown offline network server slow updated bug)
  @oses ~w(ios android mac windows linux other)
  @browsers ~w(safari chrome edge firefox samsung opera webview other)
  @error_kinds ~w(syntax runtime)

  @enforce_keys [:cause]
  defstruct [
    :cause,
    :code,
    :path,
    :user_agent,
    :os,
    :os_version,
    :browser,
    :browser_version,
    :online,
    :error_kind,
    :error_message,
    :error_source,
    :error_count,
    :locale,
    missing: []
  ]

  @type t :: %__MODULE__{
          cause: String.t(),
          code: String.t() | nil,
          path: String.t() | nil,
          user_agent: String.t() | nil,
          os: String.t() | nil,
          os_version: String.t() | nil,
          browser: String.t() | nil,
          browser_version: non_neg_integer() | nil,
          online: boolean() | nil,
          error_kind: String.t() | nil,
          error_message: String.t() | nil,
          error_source: String.t() | nil,
          error_count: non_neg_integer() | nil,
          locale: String.t() | nil,
          missing: [String.t()]
        }

  @spec causes() :: [String.t()]
  def causes, do: @causes

  @spec new(map()) :: {:ok, t()} | {:error, :invalid_cause}
  def new(params) when is_map(params) do
    case one_of(params["cause"], @causes) do
      nil ->
        {:error, :invalid_cause}

      cause ->
        {:ok,
         %__MODULE__{
           cause: cause,
           code: matching(params["code"], ~r/\A[A-Z0-9]{4,12}\z/),
           path: path(params["path"]),
           user_agent: text(params["user_agent"], 400),
           os: one_of(params["os"], @oses),
           os_version: matching(params["os_version"], ~r/\A\d{1,3}(\.\d{1,3}){0,2}\z/),
           browser: one_of(params["browser"], @browsers),
           browser_version: count(params["browser_version"], 1_000),
           online: if(is_boolean(params["online"]), do: params["online"]),
           error_kind: one_of(params["error_kind"], @error_kinds),
           error_message: text(params["error_message"], 500),
           error_source: path(params["error_source"]),
           error_count: count(params["error_count"], 10_000),
           locale: matching(params["locale"], ~r/\A[a-zA-Z]{2,3}(-[a-zA-Z]{2,4})?\z/),
           missing: missing(params["missing"])
         }}
    end
  end

  def new(_params), do: {:error, :invalid_cause}

  defp one_of(value, allowed) when is_binary(value), do: if(value in allowed, do: value)
  defp one_of(_value, _allowed), do: nil

  defp matching(value, regex) when is_binary(value), do: if(Regex.match?(regex, value), do: value)
  defp matching(_value, _regex), do: nil

  defp text(value, max) when is_binary(value) do
    case value |> String.replace(~r/[\x00-\x1F\x7F]/u, " ") |> String.trim() do
      "" -> nil
      clean -> String.slice(clean, 0, max)
    end
  end

  defp text(_value, _max), do: nil

  # Only the path: a query string or fragment may carry a token.
  defp path(value) when is_binary(value) do
    value
    |> String.split(["?", "#"], parts: 2)
    |> hd()
    |> text(300)
  end

  defp path(_value), do: nil

  defp count(value, max) when is_integer(value) and value >= 0, do: min(value, max)
  defp count(_value, _max), do: nil

  @features ~w(Promise fetch Symbol Map WeakMap Proxy Intl Object.assign)
  defp missing(values) when is_list(values),
    do: values |> Enum.filter(&(&1 in @features)) |> Enum.uniq()

  defp missing(_values), do: []
end
