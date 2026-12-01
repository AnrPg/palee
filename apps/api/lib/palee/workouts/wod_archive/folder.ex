defmodule Palee.Workouts.WodArchive.Folder do
  @moduledoc "ADR-920: a folder a person made in their «Αρχείο WOD» (nested)."

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "wod_archive_folders" do
    field :user_id, :binary_id
    field :parent_id, :binary_id
    field :name, :string
    field :icon, :string
    field :position, :integer, default: 0

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(folder \\ %__MODULE__{}, params) do
    folder
    |> cast(params, [:user_id, :parent_id, :name, :icon, :position])
    |> update_change(:name, &trim/1)
    |> validate_required([:user_id, :name])
    |> validate_length(:name, min: 1, max: 80)
    |> validate_length(:icon, min: 1, max: 16)
    |> check_constraint(:name, name: :wod_archive_folders_name_check)
    |> check_constraint(:icon, name: :wod_archive_folders_icon_check)
    |> foreign_key_constraint(:parent_id)
  end

  defp trim(value) when is_binary(value), do: String.trim(value)
  defp trim(value), do: value
end
