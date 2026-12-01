defmodule Palee.Workouts.WodArchive.HiddenItem do
  @moduledoc "ADR-920: an item the person hid from their «Αρχείο WOD» (it can come back)."

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "wod_archive_hidden" do
    field :user_id, :binary_id
    field :item_key, :string
    field :hidden_at, :utc_datetime_usec
  end
end
