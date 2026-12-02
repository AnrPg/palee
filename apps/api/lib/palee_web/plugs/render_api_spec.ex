defmodule PaleeWeb.Plugs.RenderApiSpec do
  @moduledoc """
  Serves the OpenAPI spec as JSON (`GET /api/openapi`), encoded once.

  Replaces `OpenApiSpex.Plug.RenderSpec`, which encodes the whole spec (about
  6 MB of JSON, a second of CPU) on every request. The spec comes from the
  conn like there (`OpenApiSpex.Plug.PutApiSpec` must run earlier) and its
  JSON is cached by `PaleeWeb.OpenApiSpecCache.json/2`.
  """
  @behaviour Plug

  alias OpenApiSpex.Plug.PutApiSpec
  alias PaleeWeb.OpenApiSpecCache

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    {spec, _operation_lookup} = PutApiSpec.get_spec_and_operation_lookup(conn)
    json = OpenApiSpecCache.json(PutApiSpec.spec_module(conn), spec)

    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(200, json)
  end
end
