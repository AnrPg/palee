defmodule Palee.Interests.AccountInterestOther do
  @moduledoc "«Άλλο» (ADR-950): a name a person typed that the list does not have."

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @type t :: %__MODULE__{}

  schema "account_interest_others" do
    field :user_id, :binary_id
    field :position, :integer
    field :name, :string
    field :folded, :string
    field :group, :string
    field :level, :string

    timestamps(type: :utc_datetime_usec)
  end
end
