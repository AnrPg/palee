defmodule PaleeWeb.Schemas.Mentions do
  @moduledoc "OpenAPI schemas of ADR-1040: @mentions (the list under the caret, what tokens stand for)."

  alias OpenApiSpex.Schema

  @doc "What one token in a text stands for, as a reader sees it today."
  def mention do
    %Schema{
      title: "Mention",
      type: :object,
      required: [:token, :kind, :removed],
      description: """
      One `@[…]` token of the text: `user` (a person), `organization` (a box
      or coach) or `special` (`@all`, `@coaches`, `@staff`, `@class`).
      `removed`: its person took the tag off («Αφαίρεση tag»); show the name
      as plain text, without a link.
      """,
      properties: %{
        token: %Schema{type: :string},
        kind: %Schema{type: :string, enum: ["user", "organization", "special"]},
        id: %Schema{type: :string, nullable: true},
        name: %Schema{type: :string, nullable: true},
        handle: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        href: %Schema{type: :string, nullable: true},
        starts_at: %Schema{
          type: :string,
          format: :"date-time",
          nullable: true,
          description: "`@class`: when its class starts"
        },
        class_name: %Schema{type: :string, nullable: true, description: "`@class`: its class"},
        local_time: %Schema{
          type: :string,
          nullable: true,
          description: "`@class`: its start on the box's clock (HH:MM)"
        },
        removed: %Schema{type: :boolean}
      }
    }
  end

  def mentions, do: %Schema{type: :array, items: mention()}

  def suggest_response do
    %Schema{
      title: "MentionSuggestions",
      type: :object,
      required: [:people, :organizations, :specials, :classes],
      properties: %{
        people: %Schema{
          type: :array,
          items: %Schema{
            type: :object,
            required: [:id, :nickname, :token],
            properties: %{
              id: %Schema{type: :string, format: :uuid},
              nickname: %Schema{type: :string},
              handle: %Schema{type: :string, nullable: true},
              avatar_url: %Schema{type: :string, nullable: true},
              relation: %Schema{type: :string, nullable: true},
              buddy: %Schema{type: :boolean},
              coach_badge: %Schema{type: :object, nullable: true, additionalProperties: true},
              token: %Schema{type: :string, description: "What to put in the text: `@[u:<id>]`"}
            },
            additionalProperties: true
          }
        },
        organizations: %Schema{
          type: :array,
          description: "Boxes and coaches with a public page",
          items: %Schema{
            type: :object,
            required: [:id, :name, :token],
            properties: %{
              id: %Schema{type: :string, format: :uuid},
              name: %Schema{type: :string},
              handle: %Schema{type: :string, nullable: true, description: "Its page: /b/<handle>"},
              avatar_url: %Schema{type: :string, nullable: true},
              provider_kind: %Schema{type: :string, nullable: true},
              token: %Schema{type: :string, description: "`@[o:<id>]`"}
            }
          }
        },
        classes: %Schema{
          type: :array,
          description: "`@class`: classes of the next day and a half you may speak to",
          items: %Schema{
            type: :object,
            required: [:class_id, :scheduled_at, :local_date, :local_time, :token],
            properties: %{
              class_id: %Schema{type: :string, format: :uuid},
              name: %Schema{type: :string, nullable: true},
              scheduled_at: %Schema{type: :string, format: :"date-time"},
              local_date: %Schema{type: :string, format: :date, description: "The box's day"},
              local_time: %Schema{type: :string, description: "HH:MM on the box's clock"},
              token: %Schema{type: :string, description: "`@[class:<id>]`"}
            }
          }
        },
        specials: %Schema{
          type: :array,
          items: %Schema{
            type: :object,
            required: [:special, :token],
            properties: %{
              special: %Schema{type: :string, enum: ["all", "coaches", "staff"]},
              token: %Schema{type: :string}
            }
          }
        }
      }
    }
  end
end
