defmodule PaleeWeb.Schemas.JournalNudges do
  @moduledoc "OpenAPI schemas of ADR-1000: the Feed card, «Η εβδομάδα σου», reminders and the Palee tier."

  alias OpenApiSpex.Schema
  alias Palee.Journal.Domain.NudgePolicy

  def card_response do
    %Schema{
      title: "JournalPromptResponse",
      type: :object,
      required: [:card],
      properties: %{card: card()}
    }
  end

  def card do
    %Schema{
      title: "JournalPromptCard",
      type: :object,
      nullable: true,
      required: [:kind],
      description: """
      The Feed card: `class` (a class within 6 hours, not answered),
      `pr` (a new PR, not shared), `hello` (a new account's first post),
      `day` (the first open of the day, with a rotating question).
      """,
      properties: %{
        kind: %Schema{type: :string, enum: NudgePolicy.card_kinds()},
        template: %Schema{
          type: :string,
          nullable: true,
          description: "The «day» card's question."
        },
        scheduled_class_id: %Schema{type: :string, format: :uuid},
        class_name: %Schema{type: :string, nullable: true},
        checked_in: %Schema{
          type: :boolean,
          description: "ADR-1050: false asks «Πήγες;» before «Πώς πήγε;»."
        },
        organization_slug: %Schema{type: :string, nullable: true},
        pr_id: %Schema{type: :string, format: :uuid},
        pr_name: %Schema{type: :string},
        pr_score: %Schema{type: :number},
        pr_unit: %Schema{type: :string, nullable: true}
      }
    }
  end

  def summary do
    %Schema{
      title: "JournalSummary",
      type: :object,
      required: [:streak, :week, :memories],
      properties: %{
        streak: %Schema{
          type: :object,
          required: [:weeks, :this_week, :goal, :pass_available, :passes_used],
          properties: %{
            weeks: %Schema{type: :integer, minimum: 0},
            this_week: %Schema{type: :integer, minimum: 0},
            goal: %Schema{type: :integer, minimum: 1},
            pass_available: %Schema{type: :boolean},
            passes_used: %Schema{type: :array, items: %Schema{type: :string, format: :date}}
          }
        },
        week: %Schema{
          type: :object,
          required: [
            :starts_on,
            :entries,
            :workouts,
            :notes,
            :check_ins,
            :prs,
            :posts,
            :active_days
          ],
          properties: %{
            starts_on: %Schema{type: :string, format: :date},
            entries: %Schema{type: :integer},
            workouts: %Schema{type: :integer},
            notes: %Schema{type: :integer},
            check_ins: %Schema{type: :integer},
            prs: %Schema{type: :integer},
            posts: %Schema{type: :integer},
            active_days: %Schema{type: :integer}
          }
        },
        memories: %Schema{
          type: :array,
          items: %Schema{
            title: "JournalMemory",
            type: :object,
            required: [:ago, :date, :note],
            properties: %{
              ago: %Schema{type: :string, enum: ~w(month year)},
              date: %Schema{type: :string, format: :date},
              note: %Schema{
                type: :object,
                required: [:id, :topic, :body, :written_at],
                properties: %{
                  id: %Schema{type: :string, format: :uuid},
                  topic: %Schema{type: :string},
                  body: %Schema{type: :string},
                  feel: %Schema{type: :integer, nullable: true},
                  written_at: %Schema{type: :string, format: :"date-time"}
                }
              }
            }
          }
        }
      }
    }
  end

  def reminders do
    %Schema{
      title: "JournalReminders",
      type: :object,
      required: [:frequency],
      properties: %{
        frequency: %Schema{
          type: :string,
          enum: NudgePolicy.frequencies(),
          description:
            "«Συχνά» (often), «Λίγες φορές την εβδομάδα» (few, the default), «Ποτέ» (never)."
        }
      },
      additionalProperties: false
    }
  end

  def theme_response do
    %Schema{
      title: "WeeklyThemeResponse",
      type: :object,
      required: [:theme],
      properties: %{theme: theme()}
    }
  end

  def theme do
    %Schema{
      title: "WeeklyTheme",
      type: :object,
      nullable: true,
      required: [:id, :starts_on, :title, :prompt],
      properties: %{
        id: %Schema{type: :string, format: :uuid},
        starts_on: %Schema{type: :string, format: :date},
        title: %Schema{type: :string},
        prompt: %Schema{type: :string},
        athlete: %Schema{
          type: :object,
          nullable: true,
          required: [:user_id, :nickname],
          properties: %{
            user_id: %Schema{type: :string, format: :uuid},
            nickname: %Schema{type: :string},
            avatar_url: %Schema{type: :string, nullable: true},
            story: %Schema{type: :string, nullable: true}
          }
        }
      }
    }
  end

  @texts %Schema{
    type: :object,
    additionalProperties: %Schema{type: :string, minLength: 1},
    description: "Text by locale, e.g. {\"el\": …, \"en\": …}."
  }

  def admin_theme do
    %Schema{
      title: "AdminWeeklyTheme",
      type: :object,
      required: [:starts_on, :title, :prompt],
      properties: %{
        id: %Schema{type: :string, format: :uuid},
        starts_on: %Schema{type: :string, format: :date, description: "A Monday."},
        title: @texts,
        prompt: @texts,
        athlete_user_id: %Schema{type: :string, format: :uuid, nullable: true},
        athlete_story: %{@texts | nullable: true}
      }
    }
  end

  def admin_theme_request do
    %Schema{admin_theme() | title: "AdminWeeklyThemeRequest", additionalProperties: false}
  end

  def admin_theme_list do
    %Schema{
      title: "AdminWeeklyThemes",
      type: :object,
      required: [:themes],
      properties: %{themes: %Schema{type: :array, items: admin_theme()}}
    }
  end

  def theme_templates do
    %Schema{
      title: "WeeklyThemeTemplates",
      type: :object,
      required: [:themes, :athlete_stories],
      properties: %{
        themes: %Schema{
          type: :array,
          items: %Schema{
            type: :object,
            required: [:id, :group, :title, :prompt],
            properties: %{
              id: %Schema{type: :string},
              group: %Schema{type: :string},
              title: @texts,
              prompt: @texts
            }
          }
        },
        athlete_stories: %Schema{
          type: :array,
          items: %Schema{
            type: :object,
            required: [:id, :story],
            properties: %{id: %Schema{type: :string}, story: @texts}
          }
        }
      }
    }
  end

  def render_admin_theme(theme),
    do: Map.take(theme, [:id, :starts_on, :title, :prompt, :athlete_user_id, :athlete_story])
end
