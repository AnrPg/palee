defmodule PaleeWeb.WellnessController do
  @moduledoc "Ημερολόγιο › Ευεξία of the current user: water, sleep, meals, Λιγούρα (ADR-159)."

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias Palee.Application.{
    ChangeCraving,
    ChangeWellnessEntry,
    EraseMyWellness,
    GetCravingHistory,
    GiveCravingUpdate,
    ExportMyWellness,
    GetMyWellness,
    LogCraving,
    LogWellnessEntry,
    MealPhotos,
    SetWellnessPreferences
  }

  alias Palee.Wellness
  alias PaleeWeb.Schemas.Wellness, as: Schemas
  alias PaleeWeb.WellnessJSON
  alias OpenApiSpex.{Parameter, Schema}

  action_fallback PaleeWeb.FallbackController

  tags(["Wellness"])
  security([%{"bearerAuth" => []}])

  @id %Parameter{
    name: :id,
    in: :path,
    required: true,
    schema: %Schema{type: :string, format: :uuid}
  }

  operation(:show,
    summary: "The member's wellness days (Σήμερα card, week strip) from..to, local dates",
    parameters: [
      %Parameter{
        name: :from,
        in: :query,
        required: true,
        schema: %Schema{type: :string, format: :date}
      },
      %Parameter{
        name: :to,
        in: :query,
        required: true,
        schema: %Schema{type: :string, format: :date}
      }
    ],
    responses: [ok: {"Days, entries and targets", "application/json", Schemas.overview()}]
  )

  def show(conn, params) do
    with {:ok, payload} <- GetMyWellness.call(conn.assigns.user_context, params) do
      json(conn, WellnessJSON.overview(payload))
    end
  end

  operation(:upload_meal_photo,
    summary: "Reserve an upload for a meal photo (needs your health-data consent)",
    request_body: Schemas.body(PaleeWeb.Schemas.Media.upload_request()),
    responses: [ok: {"Upload", "application/json", PaleeWeb.Schemas.Media.upload()}]
  )

  def upload_meal_photo(conn, _params) do
    with {:ok, upload} <- MealPhotos.request_upload(conn.assigns.user_context, conn.body_params),
         do: json(conn, upload)
  end

  operation(:create_entry,
    summary: "Log water, sleep or a meal",
    request_body: Schemas.body(Schemas.entry_request()),
    responses: [created: {"Entry", "application/json", Schemas.entry_response()}]
  )

  def create_entry(conn, params) do
    with {:ok, entry} <-
           LogWellnessEntry.call(conn.assigns.user_context, body_params(conn, params)) do
      conn |> put_status(:created) |> json(%{entry: WellnessJSON.entry(entry)})
    end
  end

  operation(:update_entry,
    summary: "Correct one of your wellness entries",
    parameters: [@id],
    request_body: Schemas.body(Schemas.entry_change_request()),
    responses: [ok: {"Entry", "application/json", Schemas.entry_response()}]
  )

  def update_entry(conn, %{"id" => id} = params) do
    with {:ok, entry} <-
           ChangeWellnessEntry.update(conn.assigns.user_context, id, body_params(conn, params)) do
      json(conn, %{entry: WellnessJSON.entry(entry)})
    end
  end

  operation(:delete_entry,
    summary: "Remove one of your wellness entries (undo a glass, a meal, a night)",
    parameters: [@id],
    responses: [no_content: "Deleted"]
  )

  def delete_entry(conn, %{"id" => id}) do
    with {:ok, _entry} <- ChangeWellnessEntry.delete(conn.assigns.user_context, id) do
      send_resp(conn, :no_content, "")
    end
  end

  operation(:craving_history,
    summary: "«Ιστορικό λιγούρας»: your cravings, newest first, a page at a time (ADR-970)",
    parameters: [
      %Parameter{
        name: :filter,
        in: :query,
        required: false,
        schema: %Schema{type: :string, enum: ["all", "open", "resisted", "ate_off_plan"]}
      },
      %Parameter{
        name: :cursor,
        in: :query,
        required: false,
        schema: %Schema{type: :string}
      },
      %Parameter{
        name: :limit,
        in: :query,
        required: false,
        schema: %Schema{type: :integer, minimum: 1, maximum: 100}
      },
      %Parameter{
        name: :summary_from,
        in: :query,
        required: false,
        description: "First local date of the summary line (first page only)",
        schema: %Schema{type: :string, format: :date}
      },
      %Parameter{
        name: :summary_to,
        in: :query,
        required: false,
        description: "Last local date of the summary line",
        schema: %Schema{type: :string, format: :date}
      }
    ],
    responses: [ok: {"Cravings", "application/json", Schemas.craving_history()}]
  )

  def craving_history(conn, params) do
    with {:ok, page} <- GetCravingHistory.call(conn.assigns.user_context, params) do
      json(conn, %{
        cravings: Enum.map(page.cravings, &WellnessJSON.craving/1),
        next_cursor: page.next_cursor,
        summary: page.summary
      })
    end
  end

  operation(:show_craving,
    summary: "One of your Λιγούρες, with its updates",
    parameters: [@id],
    responses: [ok: {"Craving", "application/json", Schemas.craving_response()}]
  )

  def show_craving(conn, %{"id" => id}) do
    with {:ok, craving} <- GetCravingHistory.get(conn.assigns.user_context, id) do
      json(conn, %{craving: WellnessJSON.craving(craving)})
    end
  end

  operation(:give_craving_update,
    summary: "«Δώσε ενημέρωση»: how a Λιγούρα went (ADR-970)",
    parameters: [@id],
    request_body: Schemas.body(Schemas.craving_update_request()),
    responses: [created: {"Craving", "application/json", Schemas.craving_response()}]
  )

  def give_craving_update(conn, %{"id" => id} = params) do
    with {:ok, craving} <-
           GiveCravingUpdate.call(conn.assigns.user_context, id, body_params(conn, params)) do
      conn |> put_status(:created) |> json(%{craving: WellnessJSON.craving(craving)})
    end
  end

  operation(:annotate_craving_update,
    summary: "Add or change the line of one update of a Λιγούρα",
    parameters: [
      @id,
      %Parameter{
        name: :update_id,
        in: :path,
        required: true,
        schema: %Schema{type: :string, format: :uuid}
      }
    ],
    request_body: Schemas.body(Schemas.craving_update_note_request()),
    responses: [ok: {"Craving", "application/json", Schemas.craving_response()}]
  )

  def annotate_craving_update(conn, %{"id" => id, "update_id" => update_id} = params) do
    with {:ok, craving} <-
           GiveCravingUpdate.annotate(
             conn.assigns.user_context,
             id,
             update_id,
             body_params(conn, params)
           ) do
      json(conn, %{craving: WellnessJSON.craving(craving)})
    end
  end

  operation(:create_craving,
    summary: "Log a Λιγούρα",
    request_body: Schemas.body(Schemas.craving_request()),
    responses: [created: {"Craving", "application/json", Schemas.craving_response()}]
  )

  def create_craving(conn, params) do
    with {:ok, craving} <- LogCraving.call(conn.assigns.user_context, body_params(conn, params)) do
      conn |> put_status(:created) |> json(%{craving: WellnessJSON.craving(craving)})
    end
  end

  operation(:update_craving,
    summary: "Correct a Λιγούρα; an outcome changed here joins its updates",
    parameters: [@id],
    request_body: Schemas.body(Schemas.craving_request()),
    responses: [ok: {"Craving", "application/json", Schemas.craving_response()}]
  )

  def update_craving(conn, %{"id" => id} = params) do
    with {:ok, craving} <-
           ChangeCraving.update(conn.assigns.user_context, id, body_params(conn, params)) do
      json(conn, %{craving: WellnessJSON.craving(craving)})
    end
  end

  operation(:delete_craving,
    summary: "Remove one of your Λιγούρες",
    parameters: [@id],
    responses: [no_content: "Deleted"]
  )

  def delete_craving(conn, %{"id" => id}) do
    with {:ok, _craving} <- ChangeCraving.delete(conn.assigns.user_context, id) do
      send_resp(conn, :no_content, "")
    end
  end

  operation(:preferences,
    summary: "Your wellness targets and hidden items",
    responses: [ok: {"Preferences", "application/json", Schemas.preferences_response()}]
  )

  def preferences(conn, _params) do
    %{user_id: user_id} = context = conn.assigns.user_context
    prefs = Wellness.with_context(context, fn -> Wellness.preferences(user_id) end)
    json(conn, %{preferences: WellnessJSON.preferences(prefs)})
  end

  operation(:update_preferences,
    summary: "Set your water goal, glass size, sleep goal or hidden items",
    request_body: Schemas.body(Schemas.preferences_request()),
    responses: [ok: {"Preferences", "application/json", Schemas.preferences_response()}]
  )

  def update_preferences(conn, params) do
    with {:ok, prefs} <-
           SetWellnessPreferences.call(conn.assigns.user_context, body_params(conn, params)) do
      json(conn, %{preferences: WellnessJSON.preferences(prefs)})
    end
  end

  operation(:erase,
    summary: "Delete every entry of a section (wellness, cravings); irreversible",
    parameters: [
      %Parameter{
        name: :sections,
        in: :query,
        required: true,
        schema: %Schema{type: :string, example: "wellness,cravings"}
      }
    ],
    responses: [ok: {"Rows erased per section", "application/json", Schemas.erase_response()}]
  )

  def erase(conn, params) do
    with {:ok, counts} <- EraseMyWellness.call(conn.assigns.user_context, params) do
      json(conn, %{erased: counts})
    end
  end

  operation(:export,
    summary: "Your wellness and/or cravings as JSON, meal photos as signed links",
    parameters: [
      %Parameter{
        name: :sections,
        in: :query,
        required: true,
        schema: %Schema{type: :string, example: "wellness,cravings"}
      }
    ],
    responses: [ok: {"Export", "application/json", Schemas.export_response()}]
  )

  def export(conn, params) do
    with {:ok, export} <- ExportMyWellness.call(conn.assigns.user_context, params) do
      conn
      |> put_resp_header("content-disposition", ~s(attachment; filename="palee-wellness.json"))
      |> json(export)
    end
  end

  defp body_params(conn, params), do: Map.merge(Map.drop(params, ["id"]), conn.body_params)
end
