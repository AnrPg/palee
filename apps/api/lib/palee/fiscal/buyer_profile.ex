defmodule Palee.Fiscal.BuyerProfile do
  @moduledoc """
  The billing details a member or a corporate client gave the box (ADR-830):
  printed as the buyer of their invoices. One per member (`user_id`) and one
  per corporate client (`corporate_client_id`) in a box. Validated by
  `Domain.BuyerProfilePolicy`.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @fields ~w(user_id corporate_client_id name tax_id vat_number tax_office street
             building_number postal_code city country_code email updated_by_id)a

  schema "fiscal_buyer_profiles" do
    field :organization_id, :binary_id, read_after_writes: true
    field :user_id, :binary_id
    field :corporate_client_id, :binary_id
    field :name, :string
    field :tax_id, :string
    field :vat_number, :string
    field :tax_office, :string
    field :street, :string
    field :building_number, :string
    field :postal_code, :string
    field :city, :string
    field :country_code, :string
    field :email, :string
    field :updated_by_id, :binary_id

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(profile \\ %__MODULE__{}, attrs) do
    profile
    |> cast(attrs, @fields, empty_values: [])
    |> validate_required([:name, :street, :postal_code, :city, :country_code])
    |> check_constraint(:user_id, name: :fiscal_buyer_profiles_owner_check)
    |> check_constraint(:tax_id, name: :fiscal_buyer_profiles_tax_id_check)
    |> unique_constraint(:user_id, name: :fiscal_buyer_profiles_user_index)
    |> unique_constraint(:corporate_client_id,
      name: :fiscal_buyer_profiles_corporate_client_index
    )
  end
end
