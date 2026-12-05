defmodule PaleeWeb.ClassMomentController do
  @moduledoc """
  «Πριν & μετά το τμήμα» (ADR-850).

    * `POST /api/public/class-moments/actions` - a button of the 5′-before or
      15′-after notification, answered by the phone itself (often locked,
      without a session). The signed token of the notification is the only
      key; the answer is what the phone shows next.
    * `GET|PUT /api/org/:organization_slug/me/classes/:id/feel` - the
      person's «Πώς πήγε;» of a class, read and changed in the app.
    * `POST /api/org/:organization_slug/me/classes/:id/not-today` -
      ADR-1050 «Όχι σήμερα»: the class's question goes away.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.{Parameter, Schema}
  alias Palee.Application.ClassMomentActions

  action_fallback(PaleeWeb.FallbackController)

  tags(["Class moments"])

  plug(OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true)

  @action_button %Schema{
    type: :object,
    required: [:action, :title],
    properties: %{action: %Schema{type: :string}, title: %Schema{type: :string}}
  }

  @follow_up %Schema{
    title: "ClassMomentFollowUp",
    type: :object,
    required: [:title, :body, :actions, :url],
    properties: %{
      title: %Schema{type: :string},
      body: %Schema{type: :string},
      actions: %Schema{type: :array, items: @action_button},
      url: %Schema{type: :string}
    }
  }

  @feel %Schema{
    title: "ClassFeel",
    type: :object,
    required: [:feel, :note_id],
    properties: %{
      feel: %Schema{type: :integer, minimum: 1, maximum: 3, nullable: true},
      note_id: %Schema{type: :string, format: :uuid, nullable: true}
    }
  }

  @class_id %Parameter{
    name: :id,
    in: :path,
    required: true,
    description: "Scheduled class ID",
    schema: %Schema{type: :string, format: :uuid}
  }

  @slug %Parameter{
    name: :organization_slug,
    in: :path,
    required: false,
    schema: %Schema{type: :string}
  }

  @error {"Error", "application/json", %Schema{type: :object}}

  operation(:press,
    summary: "Answer a button of a class's 5′-before or «Πώς πήγε;» notification",
    security: [],
    request_body:
      {"Button", "application/json",
       %Schema{
         type: :object,
         required: [:token, :action],
         properties: %{
           token: %Schema{type: :string, maxLength: 1024},
           action: %Schema{type: :string, maxLength: 32},
           notification_id: %Schema{type: :string, format: :uuid, nullable: true}
         }
       }},
    responses: [
      ok: {"What the phone shows next", "application/json", @follow_up},
      not_found: @error,
      unprocessable_entity: @error
    ]
  )

  def press(conn, _params) do
    body = conn.body_params

    case ClassMomentActions.perform(
           Map.get(body, :token),
           Map.get(body, :action),
           Map.get(body, :notification_id)
         ) do
      {:ok, follow_up} ->
        conn |> put_resp_header("cache-control", "private, no-store") |> json(follow_up)

      {:error, :invalid_token} ->
        {:error, :not_found}

      error ->
        error
    end
  end

  operation(:show_feel,
    summary: "The current user's «Πώς πήγε;» of a class",
    security: [%{"bearerAuth" => []}],
    parameters: [@slug, @class_id],
    responses: [ok: {"Feel", "application/json", @feel}, not_found: @error, forbidden: @error]
  )

  def show_feel(conn, %{id: id}) do
    with {:ok, feel} <- ClassMomentActions.get_feel(tenant_context(conn), actor(conn), id),
         do: json(conn, feel)
  end

  operation(:put_feel,
    summary: "Set the current user's «Πώς πήγε;» of a class (1 Tough, 2 Good, 3 Great)",
    security: [%{"bearerAuth" => []}],
    parameters: [@slug, @class_id],
    request_body:
      {"Feel", "application/json",
       %Schema{
         type: :object,
         required: [:feel],
         properties: %{feel: %Schema{type: :integer, minimum: 1, maximum: 3}}
       }},
    responses: [
      ok: {"Feel", "application/json", @feel},
      not_found: @error,
      forbidden: @error,
      unprocessable_entity: @error
    ]
  )

  def put_feel(conn, %{id: id}) do
    with {:ok, feel} <-
           ClassMomentActions.put_feel(
             tenant_context(conn),
             actor(conn),
             id,
             Map.get(conn.body_params, :feel)
           ),
         do: json(conn, feel)
  end

  operation(:not_today,
    summary: "«Όχι σήμερα»: take away a class's «Πώς πήγε;» (attendance stays as it is)",
    security: [%{"bearerAuth" => []}],
    parameters: [@slug, @class_id],
    responses: [
      no_content: {"Done", "application/json", %Schema{type: :object}},
      not_found: @error
    ]
  )

  def not_today(conn, %{id: id}) do
    with :ok <- ClassMomentActions.not_today(tenant_context(conn), actor(conn), id),
         do: send_resp(conn, :no_content, "")
  end

  @execution_id %Parameter{
    name: :id,
    in: :path,
    required: true,
    description: "Workout execution ID",
    schema: %Schema{type: :string, format: :uuid}
  }

  @execution_feel %Schema{
    title: "ExecutionClassFeel",
    type: :object,
    required: [:feel, :note_id, :scheduled_class_id],
    properties: %{
      feel: %Schema{type: :integer, minimum: 1, maximum: 3, nullable: true},
      note_id: %Schema{type: :string, format: :uuid, nullable: true},
      scheduled_class_id: %Schema{type: :string, format: :uuid}
    }
  }

  operation(:show_execution_feel,
    summary: "«Πώς πήγε;» of the class a run of the timer was of (404 for other runs)",
    security: [%{"bearerAuth" => []}],
    parameters: [@execution_id],
    responses: [ok: {"Feel", "application/json", @execution_feel}, not_found: @error]
  )

  def show_execution_feel(conn, %{id: id}) do
    with {:ok, feel} <- ClassMomentActions.execution_feel(actor(conn), id), do: json(conn, feel)
  end

  operation(:put_execution_feel,
    summary: "Set «Πώς πήγε;» of the class a run of the timer was of",
    security: [%{"bearerAuth" => []}],
    parameters: [@execution_id],
    request_body:
      {"Feel", "application/json",
       %Schema{
         type: :object,
         required: [:feel],
         properties: %{feel: %Schema{type: :integer, minimum: 1, maximum: 3}}
       }},
    responses: [
      ok: {"Feel", "application/json", @execution_feel},
      not_found: @error,
      forbidden: @error,
      unprocessable_entity: @error
    ]
  )

  def put_execution_feel(conn, %{id: id}) do
    with {:ok, feel} <-
           ClassMomentActions.put_execution_feel(
             actor(conn),
             id,
             Map.get(conn.body_params, :feel)
           ),
         do: json(conn, feel)
  end

  defp tenant_context(conn), do: conn.assigns[:tenant_context]
  defp actor(conn), do: Guardian.Plug.current_resource(conn)
end
