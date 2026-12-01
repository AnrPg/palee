defmodule Palee.Interests.AccountInterests do
  @moduledoc "One account's disciplines and a level per discipline (ADR-183, ADR-950); one row per account."

  use Ecto.Schema

  @primary_key {:user_id, :binary_id, autogenerate: false}

  @type t :: %__MODULE__{}

  schema "account_interests" do
    field :disciplines, {:array, :string}, default: []
    # %{discipline => level}
    field :levels, :map, default: %{}

    timestamps(type: :utc_datetime_usec)
  end
end
