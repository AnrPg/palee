defmodule Palee.Undo.Domain.TenantDataPolicy do
  @moduledoc """
  ADR-860 tenant data policy (ADR-117): undo rows are an hour of working
  state per person, not a record (the «Αρχείο ενεργειών» keeps what was
  done), so they are purged with the tenant and never exported as history.
  """

  alias Palee.TenantData.Domain.RetentionReview

  @policy RetentionReview.normalize!(%{
            context: "undo",
            purge_order: 5,
            disposition: :purge,
            excluded_columns: [],
            basis:
              "Undo rows let a person on the staff take back their own actions for one hour; they are working state that expires, and the activity log keeps the record of what was done.",
            tables: [%{table: "undo_entries"}]
          })

  def policy, do: @policy
end
