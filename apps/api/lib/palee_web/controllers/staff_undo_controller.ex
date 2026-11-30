defmodule PaleeWeb.StaffUndoController do
  @moduledoc """
  ADR-860: «Αναίρεση» and «Επανάληψη» of the person's own staff actions (the
  last 20, up to 1 hour), and what each reaches now.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.Schema
  alias Palee.Application.UndoStaffAction
  alias Palee.Undo
  alias PaleeWeb.Schemas.Undo, as: S

  action_fallback PaleeWeb.FallbackController

  tags(["Undo"])
  security([%{"bearerAuth" => []}])

  operation(:show,
    summary: "What «Αναίρεση» and «Επανάληψη» reach now",
    responses: [ok: {"Undo state", "application/json", S.state_response()}]
  )

  def show(conn, _params) do
    with {:ok, state} <- Undo.state(conn.assigns.tenant_context) do
      json(conn, %{state: Undo.present_state(state)})
    end
  end

  operation(:undo,
    summary: "Take back the person's newest action that can be undone",
    request_body: {"Undo", "application/json", S.undo_body()},
    responses: [
      ok: {"Undone, and the new state", "application/json", S.done_response()},
      conflict:
        {"Changed since (undo_conflict), a money action on top (finance_locked) or members heard of it (notice_confirm_required)",
         "application/json", S.error()},
      unprocessable_entity: {"Nothing to undo", "application/json", S.error()}
    ]
  )

  def undo(conn, params) do
    body = body(conn, params)

    opts =
      for {field, key} <- [{"skip_finance", :skip_finance}, {"confirm_notice", :confirm_notice}],
          body[field] == true,
          into: %{},
          do: {key, true}

    conn.assigns.tenant_context
    |> UndoStaffAction.call(:undo, opts)
    |> respond(conn)
  end

  operation(:redo,
    summary: "Do again the action the person undid most recently",
    request_body: {"Redo", "application/json", %Schema{type: :object}},
    responses: [
      ok: {"Done again, and the new state", "application/json", S.done_response()},
      conflict: {"Changed since (undo_conflict)", "application/json", S.error()},
      unprocessable_entity: {"Nothing to redo", "application/json", S.error()}
    ]
  )

  def redo(conn, _params) do
    conn.assigns.tenant_context
    |> UndoStaffAction.call(:redo, %{})
    |> respond(conn)
  end

  defp respond({:ok, result}, conn), do: json(conn, result)

  defp respond({:error, {:undo_conflict, info}}, conn),
    do: refuse(conn, :conflict, "undo_conflict", "Changed since by someone else", info)

  defp respond({:error, {:finance_locked, entry}}, conn),
    do:
      refuse(conn, :conflict, "finance_locked", "Money actions are corrected in Finance", %{
        entry: entry
      })

  defp respond({:error, {:notice_confirm_required, entry}}, conn),
    do:
      refuse(conn, :conflict, "notice_confirm_required", "Members heard of it already", %{
        entry: entry
      })

  defp respond({:error, reason}, conn) when reason in [:nothing_to_undo, :nothing_to_redo],
    do: refuse(conn, :unprocessable_entity, Atom.to_string(reason), "Nothing to do", %{})

  defp respond({:error, _reason} = error, _conn), do: error

  defp refuse(conn, status, code, message, details) do
    conn
    |> put_status(status)
    |> json(%{error: message, code: code, details: details})
  end

  # CastAndValidate may leave the body cast with atom keys.
  defp body(conn, params) do
    case conn.body_params do
      %{} = body when map_size(body) > 0 ->
        body
        |> then(fn map -> if is_struct(map), do: Map.from_struct(map), else: map end)
        |> Map.new(fn {key, value} -> {to_string(key), value} end)

      _none ->
        params
    end
  end
end
