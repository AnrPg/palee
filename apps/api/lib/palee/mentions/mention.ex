defmodule Palee.Mentions.Mention do
  @moduledoc """
  One @mention token in a text (ADR-1040): who wrote it, what text it is in,
  and whom it names (a person, a box or coach, or a group tag). A person
  who removed their tag («Αφαίρεση tag») keeps a row with `removed_at`, so
  saving the text again never brings the tag back.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Palee.Mentions.Domain.Source

  @target_kinds ~w(user organization special)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @type t :: %__MODULE__{}

  schema "mentions" do
    field :source_kind, :string
    field :source_id, :binary_id
    field :organization_id, :binary_id
    field :author_id, :binary_id, source: :user_id
    field :token, :string, source: :tag
    field :target_kind, :string
    field :target_id, :binary_id
    field :special, :string
    field :class_id, :binary_id
    field :removed_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  def changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [
      :source_kind,
      :source_id,
      :organization_id,
      :author_id,
      :token,
      :target_kind,
      :target_id,
      :special,
      :class_id
    ])
    |> validate_required([:source_kind, :source_id, :author_id, :token, :target_kind])
    |> validate_inclusion(:source_kind, Source.kinds())
    |> validate_inclusion(:target_kind, @target_kinds)
    |> unique_constraint([:source_kind, :source_id, :token])
  end
end
