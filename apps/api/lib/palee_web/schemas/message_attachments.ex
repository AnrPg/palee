defmodule PaleeWeb.Schemas.MessageAttachments do
  @moduledoc "ADR-1090: OpenAPI schemas shared by person conversations and box threads."

  alias OpenApiSpex.Schema
  alias Palee.MessageAttachments
  alias PaleeWeb.Schemas.Media

  @uuid %Schema{type: :string, format: :uuid}
  @datetime %Schema{type: :string, format: :"date-time"}

  @doc "A photo, video, GIF or file (as in posts), or a location."
  def attachment do
    media = Media.post_media()

    %Schema{
      title: "MessageAttachment",
      type: :object,
      description:
        "An upload (kind image, video, gif, file: the fields of PostMedia) or a location (kind location). A live location moves until live_until.",
      required: [:kind],
      properties:
        Map.merge(media.properties, %{
          id: %Schema{type: :string, nullable: true},
          kind: %Schema{type: :string, enum: MessageAttachments.upload_kinds() ++ ["location"]},
          status: %Schema{type: :string, nullable: true},
          mode: %Schema{type: :string, enum: MessageAttachments.location_modes(), nullable: true},
          lat: %Schema{type: :number, nullable: true},
          lng: %Schema{type: :number, nullable: true},
          accuracy_m: %Schema{type: :integer, nullable: true},
          label: %Schema{type: :string, nullable: true},
          live_until: %Schema{allOf: [@datetime], nullable: true},
          updated_at: %Schema{allOf: [@datetime], nullable: true}
        })
    }
  end

  @doc "The location a new message carries."
  def location_request do
    %Schema{
      title: "MessageLocationRequest",
      type: :object,
      required: [:mode, :lat, :lng],
      properties: %{
        mode: %Schema{type: :string, enum: MessageAttachments.location_modes()},
        lat: %Schema{type: :number, minimum: -90, maximum: 90},
        lng: %Schema{type: :number, minimum: -180, maximum: 180},
        accuracy_m: %Schema{type: :number, minimum: 0, nullable: true},
        label: %Schema{type: :string, maxLength: 120, nullable: true},
        live_minutes: %Schema{
          type: :integer,
          enum: MessageAttachments.live_minutes(),
          description: "For mode live: how long it is shared"
        }
      }
    }
  end

  @doc "A newer fix of a live location."
  def live_location_request do
    %Schema{
      title: "MessageLiveLocationRequest",
      type: :object,
      required: [:lat, :lng],
      properties: %{
        lat: %Schema{type: :number, minimum: -90, maximum: 90},
        lng: %Schema{type: :number, minimum: -180, maximum: 180},
        accuracy_m: %Schema{type: :number, minimum: 0, nullable: true}
      }
    }
  end

  @doc "Fields a message request adds for attachments."
  def request_properties do
    %{
      media_ids: %Schema{
        type: :array,
        maxItems: MessageAttachments.max_items(),
        items: @uuid,
        description: "Your own uploads (message purposes), in order"
      },
      location: location_request()
    }
  end

  @doc "Fields a message adds for attachments."
  def message_properties do
    %{
      attachments: %Schema{type: :array, items: attachment()},
      attachments_status: %Schema{type: :string, enum: ~w(ready processing failed)}
    }
  end

  def snippet do
    %Schema{
      type: :array,
      description: "The words around the match, in order; match marks the matching text",
      items: %Schema{
        title: "SearchSnippetPart",
        type: :object,
        required: [:text, :match],
        properties: %{text: %Schema{type: :string}, match: %Schema{type: :boolean}}
      }
    }
  end

  def search_hit_properties do
    %{
      message_id: @uuid,
      mine: %Schema{type: :boolean},
      created_at: @datetime,
      field: %Schema{type: :string, enum: ~w(body attachment)},
      attachment_kind: %Schema{type: :string, nullable: true},
      snippet: snippet()
    }
  end
end
