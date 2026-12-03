defmodule Palee.Journal.NudgeSetting do
  @moduledoc "ADR-1000: «Υπενθυμίσεις Journal», how often (often, few, never). No row is `few`."

  use Ecto.Schema
  import Ecto.Changeset

  alias Palee.Journal.Domain.NudgePolicy

  @primary_key {:user_id, :binary_id, autogenerate: false}

  schema "journal_nudge_settings" do
    field(:frequency, :string, default: "few")
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(setting, attrs) do
    setting
    |> cast(attrs, [:user_id, :frequency])
    |> validate_required([:user_id, :frequency])
    |> validate_inclusion(:frequency, NudgePolicy.frequencies())
    |> check_constraint(:frequency, name: :journal_nudge_settings_frequency_check)
  end
end
