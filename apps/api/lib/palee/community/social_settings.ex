defmodule Palee.Community.SocialSettings do
  @moduledoc """
  A member's social choices that follow them across gyms (ADR-142): whether
  followers see which classes they book (the «Φίλοι» chip), and whether they
  show in clubs' «Μέλη» lists (ADR-143, board 7 Q1), and whether their
  public posts show in Γύρω μου at their neighbourhood (ADR-154), and
  (ADR-193) whether the account is private (a follow is then a request; on
  by default) and whether it shows in people search, and (ADR-565) whether
  each finished WOD goes up on Palee by itself (`nil` until asked once).
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:user_id, :binary_id, autogenerate: false}

  schema "community_social_settings" do
    field :share_bookings, :boolean, default: false
    field :share_bookings_offered_at, :utc_datetime_usec
    field :hide_from_members, :boolean, default: false
    field :visible_around, :boolean, default: false
    field :private_account, :boolean, default: false
    field :searchable, :boolean, default: true
    field :auto_post_workouts, :boolean
    # ADR-561: the «Ίσως γνωρίζεις» card on the person's own Αρχική.
    field :show_follow_suggestions, :boolean, default: true

    # ADR-580: «Δέχομαι προσκλήσεις από box που ακολουθώ» (on by default).
    field :box_invites, :boolean, default: true

    # ADR-1040: «Ποιος μπορεί να με κάνει tag»: everyone, following (only
    # people I follow) or nobody.
    field :mention_policy, :string, default: "everyone"

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(settings \\ %__MODULE__{}, attrs) do
    settings
    |> cast(attrs, [
      :user_id,
      :share_bookings,
      :share_bookings_offered_at,
      :hide_from_members,
      :visible_around,
      :private_account,
      :searchable,
      :show_follow_suggestions,
      :box_invites,
      :auto_post_workouts,
      :mention_policy
    ])
    |> validate_required([:user_id, :share_bookings])
    |> validate_inclusion(:mention_policy, ~w(everyone following nobody))
  end
end
