defmodule Palee.Mentions.PlatformSetting do
  @moduledoc """
  The installation's one row of @mention limits (ADR-1040 §2.6), edited by
  the Palee team from /platform without a release: tags per text, `@all` per
  person per day, tag notifications per person per hour (more collapse into
  one).
  """

  use Ecto.Schema
  import Ecto.Changeset

  @defaults %{max_per_text: 10, all_daily_limit: 3, hourly_notifications: 30}

  @primary_key {:id, :binary_id, autogenerate: true}

  @type t :: %__MODULE__{}

  schema "mention_platform_settings" do
    field :singleton, :boolean, default: true
    field :max_per_text, :integer, default: 10
    field :all_daily_limit, :integer, default: 3
    field :hourly_notifications, :integer, default: 30
    field :updated_by_id, :binary_id

    timestamps(type: :utc_datetime_usec)
  end

  @doc "The limits when the Palee team never saved any."
  def defaults, do: @defaults

  def changeset(setting, attrs) do
    setting
    |> cast(attrs, [:max_per_text, :all_daily_limit, :hourly_notifications, :updated_by_id])
    |> validate_required([:max_per_text, :all_daily_limit, :hourly_notifications])
    |> validate_number(:max_per_text, greater_than_or_equal_to: 1, less_than_or_equal_to: 100)
    |> validate_number(:all_daily_limit, greater_than_or_equal_to: 0, less_than_or_equal_to: 50)
    |> validate_number(:hourly_notifications,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: 1000
    )
    |> unique_constraint(:singleton)
  end
end
