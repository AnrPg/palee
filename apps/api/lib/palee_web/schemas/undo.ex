defmodule PaleeWeb.Schemas.Undo do
  @moduledoc "ADR-860: undo and redo payloads."

  alias OpenApiSpex.Schema
  alias Palee.ActivityLog.Domain.Actions

  def item do
    %Schema{
      type: :object,
      nullable: true,
      description: "An action the person may undo or redo, or the money action on top",
      properties: %{
        id: %Schema{type: :string, format: :uuid},
        action: %Schema{type: :string, enum: Actions.keys()},
        kind: %Schema{type: :string, enum: ["reversible", "finance"]},
        label: %Schema{type: :string, nullable: true, description: "Who or what it touched"},
        notice: %Schema{
          type: :boolean,
          description: "It told members: undone after 5″ it asks first and sends a correction"
        },
        person_user_id: %Schema{type: :string, format: :uuid, nullable: true},
        at: %Schema{type: :string, format: :"date-time"}
      },
      required: [:id, :action, :kind, :label, :notice, :person_user_id, :at]
    }
  end

  def state do
    %Schema{
      type: :object,
      properties: %{
        undo: item(),
        redo: item(),
        finance: %Schema{
          item()
          | description: "The newest action is a money action: «🔒 Αναίρεση» explains why"
        }
      },
      required: [:undo, :redo, :finance]
    }
  end

  def state_response do
    %Schema{
      type: :object,
      properties: %{state: state()},
      required: [:state]
    }
  end

  def done_response do
    %Schema{
      type: :object,
      properties: %{state: state(), done: item()},
      required: [:state, :done]
    }
  end

  defp expect_id,
    do: %Schema{
      type: :string,
      format: :uuid,
      description:
        "The row the person means (the snackbar's, the menu's): another on top answers not_on_top"
    }

  def redo_body do
    %Schema{type: :object, properties: %{expect_id: expect_id()}}
  end

  def undo_body do
    %Schema{
      type: :object,
      properties: %{
        expect_id: expect_id(),
        skip_finance: %Schema{
          type: :boolean,
          description: "Pass over the money action on top and undo the one before it"
        },
        confirm_notice: %Schema{
          type: :boolean,
          description: "Members heard of the action: undo it and send them a correction"
        }
      }
    }
  end

  def error do
    %Schema{
      type: :object,
      properties: %{
        error: %Schema{type: :string},
        code: %Schema{
          type: :string,
          enum: [
            "undo_conflict",
            "finance_locked",
            "notice_confirm_required",
            "not_on_top",
            "undo_refused",
            "undo_busy",
            "nothing_to_undo",
            "nothing_to_redo",
            "forbidden"
          ]
        },
        details: %Schema{
          type: :object,
          additionalProperties: true,
          description:
            "undo_conflict: entry, state and, when known, by_name, by_user_id, by_action, at; finance_locked and notice_confirm_required: entry; not_on_top: state; undo_refused: entry, state, reason (forbidden, not_found, invalid; the row left the stack); undo_busy: nothing (nothing changed, the row stays)"
        }
      },
      required: [:error, :code]
    }
  end
end
