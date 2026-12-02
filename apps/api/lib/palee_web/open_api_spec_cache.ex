defmodule PaleeWeb.OpenApiSpecCache do
  @moduledoc """
  Stores the OpenAPI spec in `:persistent_term` once and never overwrites it.

  OpenApiSpex's default `PersistentTermCache` re-stores the whole spec (about
  19 MB) the first time each validated controller action is hit, to memoize
  that action's operation. Every `:persistent_term.put/2` copies the value
  into the VM's literal area and old copies are only freed lazily, so with
  ~50 validated actions the literal area (about 1 GB) runs out and the VM
  aborts (`literal_alloc: Cannot allocate …`). Skipping those re-puts only
  costs a map lookup by operation id per request.

  It also keeps the spec's JSON rendering (`json/2`), which `GET /api/openapi`
  serves: encoding the whole spec takes about a second of CPU, so encoding it
  per request made a public endpoint expensive and, under a loaded test run,
  timed tests out. The JSON is one large binary, which `:persistent_term`
  stores by reference (off-heap), so it does not touch the literal area.
  """
  @behaviour OpenApiSpex.Plug.Cache

  @impl true
  def get(spec_module), do: :persistent_term.get(key(spec_module), nil)

  @impl true
  def put(spec_module, spec_and_lookup) do
    if get(spec_module) == nil, do: :persistent_term.put(key(spec_module), spec_and_lookup)
    :ok
  end

  @impl true
  def erase(spec_module) do
    :persistent_term.erase(key(spec_module))
    :persistent_term.erase(json_key(spec_module))
    :ok
  end

  @doc """
  The JSON of `spec_module`'s spec, encoded once and then reused.

  Concurrent first calls may each encode and store it; the results are equal,
  and every later call reads the stored one.
  """
  @spec json(module(), OpenApiSpex.OpenApi.t()) :: binary()
  def json(spec_module, spec) do
    case :persistent_term.get(json_key(spec_module), nil) do
      nil ->
        json = Jason.encode!(spec)
        :persistent_term.put(json_key(spec_module), json)
        json

      json ->
        json
    end
  end

  defp key(spec_module), do: {__MODULE__, spec_module}
  defp json_key(spec_module), do: {__MODULE__, :json, spec_module}
end
