defmodule PaleeWeb.Schemas.MemberStanding do
  @moduledoc "OpenAPI shape of a member's standing (ADR-595), the same for the member and the staff."

  alias OpenApiSpex.Schema

  @statuses ~w(active trial comped unpaid overdue leaving expiring paused expired cancelled former no_package)

  def schema do
    %Schema{
      title: "MemberStanding",
      type: :object,
      nullable: true,
      description:
        "ADR-595: the status and the line under it, worked out once and shown alike to the member and the staff",
      required: [
        :access_until,
        :active_until,
        :benefit,
        :expiring_on,
        :grace_until,
        :inactive_since,
        :later_renews,
        :later_until,
        :outstanding_cents,
        :renews,
        :status,
        :unpaid_since
      ],
      properties: %{
        status: %Schema{type: :string, enum: @statuses},
        grace_until: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "The last day of the grace the member is in"
        },
        benefit: %Schema{
          type: :string,
          enum: ["grace", "free_access"],
          nullable: true,
          description:
            "ADR-612: a grace or free access the box gave; it lasts through `grace_until`"
        },
        access_until: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "Leaving or former: the last day of the package they kept"
        },
        outstanding_cents: %Schema{type: :integer, minimum: 0},
        expiring_on: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "Expiring: the last day of the package that ends first (ANR, 2026-12-05)"
        },
        later_until: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "Expiring: the last day of the member's other packages that last longer"
        },
        later_renews: %Schema{
          type: :boolean,
          description: "Expiring: one of the member's other packages renews"
        },
        unpaid_since: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "The due date of the oldest charge still open"
        },
        active_until: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description:
            "While the member trains: the last day of the package that lasts longest (ANR, 2026-12-06)"
        },
        renews: %Schema{
          type: :boolean,
          description: "While the member trains: a package renews, so there is no last day"
        },
        inactive_since: %Schema{
          type: :string,
          format: :date,
          nullable: true,
          description: "Expired, no package, cancelled or former: the first day without a package"
        }
      }
    }
  end
end
