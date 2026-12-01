defmodule PaleeWeb.Schemas.Interests do
  @moduledoc "OpenAPI schemas of a person's interests (ADR-183, ADR-950)."

  alias Palee.Interests
  alias PaleeWeb.Schemas.Community
  alias OpenApiSpex.Schema

  defdelegate body(schema), to: Community

  defp level,
    do: %Schema{
      type: :string,
      enum: Interests.levels(),
      nullable: true,
      description: "A Partners level, or null when the person did not say"
    }

  def interests do
    %Schema{
      title: "AccountInterests",
      type: :object,
      description:
        "Disciplines are keys of GET /interests/catalogue, each with its own level; " <>
          "others are names the list does not have («Άλλο»), with an optional group",
      properties: %{
        disciplines: %Schema{
          type: :array,
          items: %Schema{
            title: "InterestDiscipline",
            type: :object,
            properties: %{key: %Schema{type: :string}, level: level()},
            required: [:key, :level]
          }
        },
        others: %Schema{
          type: :array,
          maxItems: Interests.max_others(),
          items: %Schema{
            title: "InterestOther",
            type: :object,
            properties: %{
              name: %Schema{type: :string, minLength: 2, maxLength: 40},
              group: %Schema{
                type: :string,
                nullable: true,
                description: "A discipline group key of the catalogue, or null"
              },
              level: level()
            },
            required: [:name, :group, :level]
          }
        }
      },
      required: [:disciplines, :others]
    }
  end

  def response do
    %Schema{
      title: "AccountInterestsResponse",
      type: :object,
      properties: %{interests: interests()},
      required: [:interests]
    }
  end

  def catalogue do
    %Schema{
      title: "InterestsCatalogue",
      type: :object,
      description:
        "What a person can pick: groups in picker order (clients translate the keys; " <>
          "additions carry their own labels), and the most done or offered keys",
      properties: %{
        groups: %Schema{
          type: :array,
          items: %Schema{
            title: "InterestGroup",
            type: :object,
            properties: %{
              key: %Schema{type: :string},
              items: %Schema{type: :array, items: %Schema{type: :string}}
            },
            required: [:key, :items]
          }
        },
        additions: %Schema{
          type: :array,
          items: %Schema{
            title: "InterestAddition",
            type: :object,
            properties: %{
              key: %Schema{type: :string},
              family: %Schema{type: :string},
              labels: %Schema{
                type: :object,
                additionalProperties: %Schema{type: :string},
                description:
                  "Label per locale (en, el, de, es, fr, it, nl, pt_PT, ru, bg, ar, he)"
              }
            },
            required: [:key, :family, :labels]
          }
        },
        popular: %Schema{type: :array, items: %Schema{type: :string}}
      },
      required: [:groups, :additions, :popular]
    }
  end
end
