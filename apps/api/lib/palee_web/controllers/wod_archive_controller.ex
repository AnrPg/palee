defmodule PaleeWeb.WodArchiveController do
  @moduledoc """
  ADR-920: the person's «Αρχείο WOD» across every box and coach, and their
  own arrangement of it (folders, moves and copies, hidden items).
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias Guardian.Plug, as: GuardianPlug
  alias OpenApiSpex.{MediaType, Parameter, RequestBody, Schema}
  alias Palee.Application.{GetWodArchive, WodArchiveArrangement}

  action_fallback PaleeWeb.FallbackController

  tags(["Me"])
  security([%{"bearerAuth" => []}])

  @folder_id %Parameter{
    name: :id,
    in: :path,
    required: true,
    schema: %Schema{type: :string, format: :uuid}
  }

  @folder %Schema{
    type: :object,
    properties: %{
      id: %Schema{type: :string, format: :uuid},
      parent_id: %Schema{type: :string, format: :uuid, nullable: true},
      name: %Schema{type: :string},
      icon: %Schema{type: :string, nullable: true},
      position: %Schema{type: :integer}
    },
    required: [:id, :parent_id, :name, :icon, :position]
  }

  @arrangement %Schema{
    type: :object,
    properties: %{
      folders: %Schema{type: :array, items: @folder},
      placements: %Schema{
        type: :array,
        description:
          "Where the person put items: `folder_id` null = also in its automatic folder (kept by a copy).",
        items: %Schema{
          type: :object,
          properties: %{
            item_key: %Schema{type: :string},
            folder_id: %Schema{type: :string, format: :uuid, nullable: true}
          },
          required: [:item_key, :folder_id]
        }
      },
      hidden: %Schema{type: :array, items: %Schema{type: :object, additionalProperties: true}}
    },
    required: [:folders, :placements, :hidden]
  }

  @archive %Schema{
    type: :object,
    properties: %{
      items: %Schema{
        type: :array,
        description:
          "Programme WODs (`assigned`, at once) and the WODs of classes the person held a place in (`class`). `reveal.state` locked: only the name and type, `opens_at` when free cancellation ends (null: access closed or no place yet).",
        items: %Schema{type: :object, additionalProperties: true}
      },
      providers: %Schema{type: :array, items: %Schema{type: :object, additionalProperties: true}},
      folders: %Schema{type: :array, items: @folder},
      placements: %Schema{type: :array, items: %Schema{type: :object, additionalProperties: true}},
      hidden: %Schema{type: :array, items: %Schema{type: :string}}
    },
    required: [:items, :providers, :folders, :placements, :hidden]
  }

  @keys_body %Schema{
    type: :object,
    properties: %{
      keys: %Schema{type: :array, items: %Schema{type: :string}, minItems: 1, maxItems: 500},
      folder_id: %Schema{type: :string, format: :uuid, nullable: true},
      mode: %Schema{type: :string, enum: ["move", "copy"]},
      hidden: %Schema{type: :boolean}
    },
    required: [:keys]
  }

  @folder_body %Schema{
    type: :object,
    properties: %{
      name: %Schema{type: :string, minLength: 1, maxLength: 80},
      icon: %Schema{type: :string, nullable: true, maxLength: 16},
      parent_id: %Schema{type: :string, format: :uuid, nullable: true},
      position: %Schema{type: :integer}
    }
  }

  @folder_request %RequestBody{
    required: true,
    content: %{"application/json" => %MediaType{schema: @folder_body}}
  }

  @keys_request %RequestBody{
    required: true,
    content: %{"application/json" => %MediaType{schema: @keys_body}}
  }

  operation(:index,
    summary: "Your «Αρχείο WOD»: every WOD your coaches gave you and your classes held",
    responses: [ok: {"WOD archive", "application/json", @archive}]
  )

  def index(conn, _params) do
    account = GuardianPlug.current_resource(conn)

    with {:ok, archive} <- GetWodArchive.call(conn.assigns.user_context, account),
         do: json(conn, archive)
  end

  operation(:create_folder,
    summary: "A new folder of your own in the WOD archive",
    request_body: @folder_request,
    responses: [created: {"Folder", "application/json", @folder}]
  )

  def create_folder(conn, _params) do
    with {:ok, folder} <-
           WodArchiveArrangement.create_folder(conn.assigns.user_context, conn.body_params) do
      conn |> put_status(:created) |> json(folder)
    end
  end

  operation(:update_folder,
    summary: "Rename a folder, change its icon or move it",
    parameters: [@folder_id],
    request_body: @folder_request,
    responses: [ok: {"Folder", "application/json", @folder}]
  )

  def update_folder(conn, %{"id" => id}) do
    with {:ok, folder} <-
           WodArchiveArrangement.update_folder(conn.assigns.user_context, id, conn.body_params),
         do: json(conn, folder)
  end

  operation(:delete_folder,
    summary: "Delete a folder: its items go back to their automatic folders",
    parameters: [@folder_id],
    responses: [no_content: "Deleted"]
  )

  def delete_folder(conn, %{"id" => id}) do
    with :ok <- WodArchiveArrangement.delete_folder(conn.assigns.user_context, id),
         do: send_resp(conn, :no_content, "")
  end

  operation(:place,
    summary: "Move or copy items into a folder (null: back to the automatic folder)",
    request_body: @keys_request,
    responses: [ok: {"Arrangement", "application/json", @arrangement}]
  )

  def place(conn, _params) do
    with {:ok, arrangement} <-
           WodArchiveArrangement.place(conn.assigns.user_context, conn.body_params),
         do: json(conn, arrangement)
  end

  operation(:unplace,
    summary: "Take copies of items out of one folder",
    request_body: @keys_request,
    responses: [ok: {"Arrangement", "application/json", @arrangement}]
  )

  def unplace(conn, _params) do
    with {:ok, arrangement} <-
           WodArchiveArrangement.unplace(conn.assigns.user_context, conn.body_params),
         do: json(conn, arrangement)
  end

  operation(:hide,
    summary: "Hide items from the archive, or bring them back",
    request_body: @keys_request,
    responses: [ok: {"Arrangement", "application/json", @arrangement}]
  )

  def hide(conn, _params) do
    with {:ok, arrangement} <-
           WodArchiveArrangement.set_hidden(conn.assigns.user_context, conn.body_params),
         do: json(conn, arrangement)
  end
end
