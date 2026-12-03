defmodule Palee.Journal.Nudge do
  @moduledoc """
  ADR-1000: one Journal push or Feed card a person was given, one per
  channel and local day. Its `kind` and `template` hold the caps and the
  rotation; a card's `dismissed_at` is its ✕ (3-day snooze of the kind).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Palee.Journal.Domain.NudgePolicy

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @channels ~w(push card)

  schema "journal_nudges" do
    field(:user_id, :binary_id)
    field(:channel, :string)
    field(:kind, :string)
    field(:template, :string)
    field(:local_date, :date)
    field(:dismissed_at, :utc_datetime_usec)
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  def channels, do: @channels

  def changeset(nudge, attrs) do
    nudge
    |> cast(attrs, [:user_id, :channel, :kind, :template, :local_date, :dismissed_at])
    |> validate_required([:user_id, :channel, :kind, :local_date])
    |> validate_inclusion(:channel, @channels)
    |> validate_inclusion(:kind, NudgePolicy.card_kinds() ++ NudgePolicy.push_kinds())
    |> check_constraint(:channel, name: :journal_nudges_channel_check)
    |> unique_constraint([:user_id, :channel, :local_date],
      name: :journal_nudges_user_id_channel_local_date_index
    )
  end
end
