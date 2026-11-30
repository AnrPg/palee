defmodule Palee.Organizations.BoxRelationRequest do
  @moduledoc """
  ADR-871: a person asking their box for another relation (Μέλος box, Online
  αθλητής, or both). `requested` until staff answer; accepted, it is
  `applied` at once or `scheduled` until `starts_on`.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @relations ~w(member athlete both)
  @statuses ~w(requested scheduled applied declined cancelled)

  schema "box_relation_requests" do
    field :organization_id, :binary_id, read_after_writes: true
    field :user_id, :binary_id
    field :from_relation, :string
    field :to_relation, :string
    field :starts_on, :date
    field :status, :string, default: "requested"
    field :decided_at, :utc_datetime_usec
    field :decided_by_id, :binary_id
    field :applied_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  def statuses, do: @statuses

  def create_changeset(params) do
    %__MODULE__{}
    |> cast(params, [
      :user_id,
      :from_relation,
      :to_relation,
      :starts_on,
      :status,
      :decided_at,
      :decided_by_id,
      :applied_at
    ])
    |> validate_required([:user_id, :to_relation, :status])
    |> validate_inclusion(:to_relation, @relations)
    |> validate_inclusion(:from_relation, @relations)
    |> validate_inclusion(:status, @statuses)
    |> unique_constraint([:organization_id, :user_id],
      name: :box_relation_requests_one_open_index
    )
  end

  def update_changeset(request, params) do
    request
    |> cast(params, [:status, :decided_at, :decided_by_id, :applied_at])
    |> validate_required([:status])
    |> validate_inclusion(:status, @statuses)
  end
end
