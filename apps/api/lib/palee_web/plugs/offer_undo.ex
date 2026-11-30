defmodule PaleeWeb.Plugs.OfferUndo do
  @moduledoc """
  ADR-860: after a staff request that changed something (POST, PUT, PATCH
  or DELETE answering 2xx), stores what the person may undo and tells the
  screens in the `x-palee-undo` header (URI-encoded JSON of
  `Palee.Undo.present/1`):

    * the use case offered an undo (`Palee.Undo.offer/1`) that belongs to
      this route (its key is `:reversible` in `PaleeWeb.RouteUndo`, the
      offer names that key or none, and its undo operation is one the key
      lists): a reversible row, with the route's capabilities, so an undo
      later needs one of them still. An offer of a use case reused inside
      another action, or two offers in one request, give nothing to undo;
    * the route is a money change (`PaleeWeb.RouteUndo`): a finance row, so
      the screens show «🔒 Αναίρεση» (ANR pick 12);
    * anything else: nothing to undo, but what could be redone is discarded
      (a newer action ends it).

  The undo and redo requests themselves (`StaffUndoController`) and replayed
  idempotent requests are left alone. A row that cannot be written is logged;
  the response is never changed otherwise.
  """

  import Plug.Conn

  alias Palee.Undo
  alias PaleeWeb.{RouteActivity, RouteCapabilities, RouteUndo}
  alias PaleeWeb.Plugs.RecordActivity

  require Logger

  @header "x-palee-undo"
  @methods ~w(POST PUT PATCH DELETE)

  def header, do: @header

  def init(opts), do: opts

  def call(%{method: method} = conn, _opts) when method in @methods do
    Undo.clear_offer()
    register_before_send(conn, &offer/1)
  end

  def call(conn, _opts), do: conn

  defp offer(%{status: status} = conn) when status in 200..299 do
    offer = Undo.take_offer()

    with false <- conn.private[:phoenix_controller] == PaleeWeb.StaffUndoController,
         false <- RecordActivity.replayed?(conn),
         %{organization_id: _, user_id: user_id} = context when is_binary(user_id) <-
           conn.assigns[:tenant_context] do
      key = route_key(conn)
      remember(conn, context, offer, key, RouteUndo.class(key))
    else
      _skip -> conn
    end
  rescue
    error ->
      Logger.error("undo_offer_failed #{Exception.format(:error, error, __STACKTRACE__)}")
      conn
  end

  defp offer(conn) do
    Undo.take_offer()
    conn
  end

  defp remember(conn, context, %{} = offer, key, :reversible) do
    if offer[:action] in [nil, key] and offer.undo_op in RouteUndo.operations(key) and
         (offer.redo_op == nil or offer.redo_op in RouteUndo.operations(key)) do
      attrs =
        Map.merge(offer, %{
          action: key,
          kind: "reversible",
          subject: Map.merge(subject(conn), offer[:subject] || %{}),
          capabilities: capabilities(conn)
        })

      store(conn, context, attrs)
    else
      foreign(conn, context, offer, key)
    end
  end

  defp remember(conn, context, %{} = offer, key, _class), do: foreign(conn, context, offer, key)

  defp remember(conn, context, :ambiguous, key, _class) do
    Logger.warning("undo_offer_ambiguous key=#{inspect(key)}")
    Undo.discard_redos(context)
    conn
  end

  defp remember(conn, context, nil, key, :finance) do
    store(conn, context, %{action: key, kind: "finance", subject: subject(conn)})
  end

  defp remember(conn, context, nil, _key, _class) do
    Undo.discard_redos(context)
    conn
  end

  # An offer that is not this route's own: nothing to undo (the inverse
  # would be wrong), and a newer action still ends the redos.
  defp foreign(conn, context, offer, key) do
    Logger.warning(
      "undo_offer_foreign key=#{inspect(key)} offer_action=#{inspect(offer[:action])} op=#{inspect(offer.undo_op)}"
    )

    Undo.discard_redos(context)
    conn
  end

  defp capabilities(conn) do
    case RouteCapabilities.for_action(
           conn.private[:phoenix_controller],
           conn.private[:phoenix_action]
         ) do
      list when is_list(list) -> Enum.map(list, &to_string/1)
      _none -> []
    end
  end

  defp store(conn, context, attrs) do
    case Undo.record(context, attrs) do
      {:ok, entry} ->
        put_resp_header(conn, @header, encode(Undo.present(entry)))

      {:error, reason} ->
        Logger.warning("undo_record_failed #{inspect(reason)}")
        conn
    end
  end

  defp encode(item), do: item |> Jason.encode!() |> URI.encode(&URI.char_unreserved?/1)

  defp route_key(conn) do
    case RouteActivity.key(
           conn.private[:phoenix_controller],
           conn.private[:phoenix_action],
           conn.path_params
         ) do
      key when is_binary(key) -> key
      _skip -> nil
    end
  end

  # The ids the path named (to find who changed the same thing later) and
  # the person it was about (to open their finance from the 🔒 popup).
  defp subject(conn) do
    ids =
      conn.path_params
      |> Map.new(fn {key, value} -> {to_string(key), to_string(value)} end)
      |> Map.drop(["organization_slug"])

    case RecordActivity.person_user_id(conn) do
      person when is_binary(person) -> Map.put(ids, "person_user_id", person)
      _none -> ids
    end
  end
end
