defmodule Palee.Identity.PasswordResetRequest do
  @moduledoc "ADR-187: a person's open request to have their password reset."
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "password_reset_requests" do
    field :status, :string, default: "open"
    field :claimed_at, :utc_datetime_usec
    field :link_token_hash, :binary, redact: true
    field :link_expires_at, :utc_datetime_usec
    field :link_issued_at, :utc_datetime_usec
    # ADR-206: HMAC of the requesting client's IP (caps handler requests a day).
    field :requester_key, :binary, redact: true
    # ADR-1030: a closed request stays, so the vendor's log can open it.
    field :closed_at, :utc_datetime_usec
    field :closed_outcome, :string
    # ADR-1030: how many links were issued; the second one replaced the first.
    field :link_issue_count, :integer, default: 0
    field :taken_over_at, :utc_datetime_usec
    # ADR-1030: a link went by email to an address the person never confirmed.
    field :unverified_email, :string
    field :unverified_email_link_at, :utc_datetime_usec

    belongs_to :login, Palee.Identity.Login
    belongs_to :user, Palee.Identity.User
    belongs_to :claimed_by, Palee.Identity.User, foreign_key: :claimed_by_user_id
    belongs_to :link_issued_by, Palee.Identity.User, foreign_key: :link_issued_by_user_id
    belongs_to :closed_by, Palee.Identity.User, foreign_key: :closed_by_user_id

    belongs_to :previous_link_issued_by, Palee.Identity.User,
      foreign_key: :previous_link_issued_by_user_id

    belongs_to :taken_over_from, Palee.Identity.User, foreign_key: :taken_over_from_user_id

    timestamps(type: :utc_datetime_usec)
  end

  def create_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:login_id, :user_id, :requester_key])
    |> validate_required([:login_id, :user_id])
    |> unique_constraint(:login_id, name: :password_reset_requests_open_login_id_index)
  end

  def update_changeset(request, params) do
    request
    |> cast(params, [
      :status,
      :claimed_by_user_id,
      :claimed_at,
      :link_token_hash,
      :link_expires_at,
      :link_issued_by_user_id,
      :link_issued_at,
      :link_issue_count,
      :previous_link_issued_by_user_id,
      :taken_over_from_user_id,
      :taken_over_at,
      :closed_at,
      :closed_outcome,
      :closed_by_user_id,
      :unverified_email,
      :unverified_email_link_at
    ])
    |> validate_inclusion(:status, ["open", "link_issued"])
    |> validate_inclusion(:closed_outcome, ["completed", "rejected", "dismissed"])
    |> unique_constraint(:login_id, name: :password_reset_requests_open_login_id_index)
  end
end
