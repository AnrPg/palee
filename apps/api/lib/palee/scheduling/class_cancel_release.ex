defmodule Palee.Scheduling.ClassCancelRelease do
  @moduledoc """
  ADR-920: a person who held a place in a class when the box cancelled it
  for everyone. Cancelling deletes the class's bookings, and these people
  keep the class's WOD («Αρχείο WOD», ANR pick 11B).
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "class_cancel_releases" do
    field :organization_id, :binary_id
    field :scheduled_class_id, :binary_id
    field :user_id, :binary_id
    field :released_at, :utc_datetime_usec
  end
end
