defmodule PaleeWeb.Schemas.BoxRelations do
  @moduledoc "ADR-871: the relation with a box (Μέλος box, Online αθλητής, or both)."

  alias OpenApiSpex.Schema

  @relations ~w(member athlete both)
  @statuses ~w(requested scheduled applied declined cancelled)

  def request do
    %Schema{
      title: "BoxRelationRequest",
      type: :object,
      properties: %{
        id: %Schema{type: :string, format: :uuid},
        status: %Schema{type: :string, enum: @statuses},
        from_relation: %Schema{type: :string, enum: @relations, nullable: true},
        to_relation: %Schema{type: :string, enum: @relations},
        starts_on: %Schema{type: :string, format: :date, nullable: true},
        requested_at: %Schema{type: :string, format: :"date-time"}
      },
      required: [:from_relation, :id, :requested_at, :starts_on, :status, :to_relation]
    }
  end

  def box do
    %Schema{
      title: "MyBoxRelation",
      type: :object,
      properties: %{
        organization: %Schema{
          type: :object,
          properties: %{
            id: %Schema{type: :string, format: :uuid},
            slug: %Schema{type: :string},
            name: %Schema{type: :string},
            provider_kind: %Schema{type: :string, enum: ~w(gym coach organiser)}
          },
          required: [:id, :name, :provider_kind, :slug]
        },
        relation: %Schema{type: :string, enum: @relations},
        offers_online: %Schema{type: :boolean},
        staff: %Schema{type: :boolean},
        after_bookings_on: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "The day after the person's last booked class, when they have one"
        },
        request: %Schema{allOf: [request()], nullable: true}
      },
      required: [:after_bookings_on, :offers_online, :organization, :relation, :request, :staff]
    }
  end

  def mine_list do
    %Schema{
      title: "MyBoxRelationList",
      type: :object,
      properties: %{boxes: %Schema{type: :array, items: box()}},
      required: [:boxes]
    }
  end

  def change_body do
    %Schema{
      title: "BoxRelationChange",
      type: :object,
      properties: %{
        relation: %Schema{type: :string, enum: @relations},
        after_bookings: %Schema{
          type: :boolean,
          description: "Start after the last booked class, so those bookings stay"
        }
      },
      required: [:relation]
    }
  end

  def change_response do
    %Schema{
      title: "BoxRelationChangeResponse",
      type: :object,
      properties: %{
        outcome: %Schema{type: :string, enum: ~w(changed scheduled requested)},
        box: %Schema{allOf: [box()], nullable: true}
      },
      required: [:box, :outcome]
    }
  end

  def cancel_response do
    %Schema{
      title: "BoxRelationCancelResponse",
      type: :object,
      properties: %{box: %Schema{allOf: [box()], nullable: true}},
      required: [:box]
    }
  end

  def staff do
    %Schema{
      title: "StaffBoxRelationRequest",
      type: :object,
      properties:
        Map.merge(request().properties, %{
          decided_at: %Schema{type: :string, format: :"date-time", nullable: true},
          person: %Schema{
            type: :object,
            nullable: true,
            properties: %{
              id: %Schema{type: :string, format: :uuid},
              nickname: %Schema{type: :string},
              handle: %Schema{type: :string, nullable: true},
              avatar_url: %Schema{type: :string, nullable: true}
            },
            required: [:avatar_url, :handle, :id, :nickname]
          }
        }),
      required: [
        :decided_at,
        :from_relation,
        :id,
        :person,
        :requested_at,
        :starts_on,
        :status,
        :to_relation
      ]
    }
  end

  def staff_list do
    %Schema{
      title: "StaffBoxRelationRequestList",
      type: :object,
      properties: %{requests: %Schema{type: :array, items: staff()}},
      required: [:requests]
    }
  end

  def staff_response do
    %Schema{
      title: "StaffBoxRelationRequestResponse",
      type: :object,
      properties: %{request: staff()},
      required: [:request]
    }
  end
end
