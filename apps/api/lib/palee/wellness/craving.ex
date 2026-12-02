defmodule Palee.Wellness.Craving do
  @moduledoc """
  Λιγούρα (ADR-159 §3, mockup 22). Private by default; the outcome can be set
  later; a support request is stamped when the member asks for it. Every
  «Δώσε ενημέρωση» answer is kept in `updates`, oldest first (ADR-970).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Palee.Journal.Domain.Visibility
  alias Palee.Wellness.CravingUpdate
  alias Palee.Wellness.Domain.CravingPolicy

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @type t :: %__MODULE__{}

  schema "craving_entries" do
    field(:user_id, :binary_id)
    field(:organization_id, :binary_id)
    field(:occurred_at, :utc_datetime_usec)
    field(:occurred_tz, :string, default: "UTC")
    field(:occurred_on, :date)
    field(:intensity, :integer)
    field(:triggers, {:array, :string}, default: [])
    field(:outcome, :string)
    field(:outcome_at, :utc_datetime_usec)
    field(:note, :string)
    field(:support_requested_at, :utc_datetime_usec)
    field(:follow_up_at, :utc_datetime_usec)
    field(:followed_up_at, :utc_datetime_usec)
    field(:follow_ups_sent, :integer, default: 0)
    field(:journal_visibility, :string, default: "private")
    field(:deleted_at, :utc_datetime_usec)

    embeds_many(:updates, CravingUpdate, on_replace: :delete)

    timestamps(type: :utc_datetime_usec)
  end

  @editable ~w(occurred_at occurred_tz occurred_on intensity triggers outcome outcome_at note
               support_requested_at follow_up_at)a

  def create_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:user_id, :organization_id, :journal_visibility | @editable])
    |> validate_required([:user_id, :occurred_at, :occurred_tz, :occurred_on, :intensity])
    |> validate_common()
    |> foreign_key_constraint(:organization_id)
  end

  @doc "A correction (ADR-159); `updates` is the new timeline when the outcome changed with it."
  def change_changeset(%__MODULE__{} = craving, attrs, updates \\ nil) do
    craving
    |> cast(attrs, @editable ++ [:followed_up_at])
    |> validate_required([:occurred_at, :occurred_tz, :occurred_on, :intensity])
    |> validate_common()
    |> put_updates(updates)
  end

  defp put_updates(changeset, nil), do: changeset

  defp put_updates(changeset, updates) do
    changeset
    |> put_embed(:updates, embed(changeset.data, updates))
    |> validate_length(:updates, max: CravingPolicy.updates_max())
    |> check_constraint(:updates, name: :craving_entries_updates_check)
  end

  # A kept update is changed in place (Ecto ignores a plain struct with a
  # known id); a new one is inserted.
  defp embed(%__MODULE__{updates: current}, updates) do
    known = Map.new(current || [], &{&1.id, &1})

    Enum.map(updates, fn update ->
      case Map.fetch(known, update.id) do
        {:ok, existing} -> change(existing, Map.take(update, [:at, :outcome, :note]))
        :error -> struct(CravingUpdate, update)
      end
    end)
  end

  @doc "Stamps a «Πώς πήγε;» that went out, and counts it."
  def followed_up_changeset(%__MODULE__{} = craving, %DateTime{} = at) do
    craving
    |> change(followed_up_at: at, follow_ups_sent: (craving.follow_ups_sent || 0) + 1)
    |> check_constraint(:follow_ups_sent, name: :craving_entries_follow_ups_sent_check)
  end

  @doc """
  Records the member's updates (ADR-970): `changes` are the outcome and
  follow-up fields `CravingPolicy` worked out, `updates` the whole timeline.
  """
  def update_changeset(%__MODULE__{} = craving, changes, updates) when is_list(updates) do
    craving
    |> change(Map.take(changes, [:outcome, :outcome_at, :follow_up_at, :followed_up_at]))
    |> put_embed(:updates, embed(craving, updates))
    |> validate_inclusion(:outcome, CravingPolicy.outcomes())
    |> validate_length(:updates, max: CravingPolicy.updates_max())
    |> check_constraint(:outcome, name: :craving_entries_outcome_check)
    |> check_constraint(:updates, name: :craving_entries_updates_check)
  end

  def visibility_changeset(%__MODULE__{} = craving, rung) do
    craving
    |> change(journal_visibility: rung)
    |> validate_inclusion(:journal_visibility, Visibility.rungs())
    |> check_constraint(:journal_visibility, name: :craving_entries_journal_visibility_check)
  end

  def delete_changeset(%__MODULE__{} = craving, %DateTime{} = now),
    do: change(craving, deleted_at: now)

  defp validate_common(changeset) do
    range = CravingPolicy.intensity_range()

    changeset
    |> validate_number(:intensity,
      greater_than_or_equal_to: range.first,
      less_than_or_equal_to: range.last
    )
    |> validate_subset(:triggers, CravingPolicy.triggers())
    |> validate_inclusion(:outcome, CravingPolicy.outcomes())
    |> validate_length(:note, min: 1, max: CravingPolicy.note_max())
    |> validate_inclusion(:journal_visibility, Visibility.rungs())
    |> check_constraint(:outcome, name: :craving_entries_outcome_check)
  end
end
