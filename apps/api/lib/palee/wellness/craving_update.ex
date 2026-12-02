defmodule Palee.Wellness.CravingUpdate do
  @moduledoc """
  One «Δώσε ενημέρωση» answer on a craving (ADR-970): when, how it went, and
  an optional line the member added. Kept in order inside the craving, so
  the craving card shows a timeline instead of only the latest outcome.
  `Palee.Wellness.Domain.CravingPolicy` decides every value.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}

  @type t :: %__MODULE__{}

  embedded_schema do
    field(:at, :utc_datetime_usec)
    field(:outcome, :string)
    field(:note, :string)
  end
end
