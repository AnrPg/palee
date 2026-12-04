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
        removed: %Schema{type: :boolean}
      }
    }
  end

  def mentions, do: %Schema{type: :array, items: mention()}

  def suggest_response do
    %Schema{
      title: "MentionSuggestions",
      type: :object,
      required: [:people, :specials],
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
