defmodule Palee.Undo.Entry do
  @moduledoc """
  ADR-860: one action a person on the staff may undo or redo for 1 hour
  (`Palee.Undo.Domain.Stack` decides which). A `finance` row is never undone:
  it only tells the screens to show «🔒 Αναίρεση».
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Palee.Undo.Domain.Stack

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "undo_entries" do
    field :organization_id, :binary_id, read_after_writes: true
    field :actor_user_id, :binary_id
    field :action, :string
    field :kind, :string, default: "reversible"
    field :status, :string, default: "done"
    field :label, :string
    field :notice, :boolean, default: false
    field :subject, :map, default: %{}
    field :capabilities, {:array, :string}, default: []
    field :undo_op, :string
    field :undo_args, :map, default: %{}
    field :redo_op, :string
    field :redo_args, :map, default: %{}
    field :changed_at, :utc_datetime_usec
    field :expires_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @fields [
    :actor_user_id,
    :action,
    :kind,
    :label,
    :notice,
    :subject,
    :capabilities,
    :undo_op,
    :undo_args,
    :redo_op,
    :redo_args,
    :changed_at,
    :expires_at
  ]

  @doc "A new row, `done` now."
  def changeset(params) do
    %__MODULE__{}
    |> cast(params, @fields)
    |> update_change(:label, &trim_label/1)
    |> validate_required([:actor_user_id, :action, :kind, :changed_at, :expires_at])
    |> validate_inclusion(:kind, Stack.kinds())
    |> validate_op()
  end

  defp validate_op(changeset) do
    if get_field(changeset, :kind) == "reversible",
      do: validate_required(changeset, [:undo_op]),
      else: changeset
  end

  defp trim_label(nil), do: nil
  defp trim_label(label) when is_binary(label), do: label |> String.trim() |> String.slice(0, 200)
end
