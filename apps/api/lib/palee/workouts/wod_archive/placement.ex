defmodule Palee.Workouts.WodArchive.Placement do
  @moduledoc """
  ADR-920: an item of the «Αρχείο WOD» the person put in one of their
  folders (`folder_id`), or kept in its automatic folder too (nil) after
  copying it elsewhere.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "wod_archive_placements" do
    field :user_id, :binary_id
    field :item_key, :string
    field :folder_id, :binary_id

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
