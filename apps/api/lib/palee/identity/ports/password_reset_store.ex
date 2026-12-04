defmodule Palee.Identity.Ports.PasswordResetStore do
  @moduledoc "ADR-187: storage of password reset requests, their log and recovery codes."

  alias Palee.Identity.PasswordResetRequest

  @type handler :: %{
          user_id: Ecto.UUID.t(),
          source: String.t(),
          organization_id: Ecto.UUID.t() | nil,
          organization_name: String.t() | nil
        }

  @type inbox_entry :: %{
          request: PasswordResetRequest.t(),
          person: map(),
          claimer: map() | nil,
          link_issuer: map() | nil,
          previous_link_issuer: map() | nil,
          taken_over_from: map() | nil,
          closed_by: map() | nil,
          archived: boolean(),
          sources: [String.t()],
          organizations: [String.t()]
        }

  @callback handlers(Ecto.UUID.t()) :: [handler()]
  @callback get_request(Ecto.UUID.t()) :: PasswordResetRequest.t() | nil
  @doc "The login's request that is still open (ADR-1030: closed ones stay stored)."
  @callback get_request_for_login(Ecto.UUID.t()) :: PasswordResetRequest.t() | nil
  @callback get_request_by_token_hash(binary()) :: PasswordResetRequest.t() | nil
  @doc "ADR-206: the request holding the link, locked for the rest of the transaction."
  @callback lock_request_by_token_hash(binary()) :: PasswordResetRequest.t() | nil
  @doc "ADR-206: how many requests the client filed since `since` (still open)."
  @callback count_requests_from(binary(), DateTime.t()) :: non_neg_integer()
  @doc """
  ADR-206: runs `fun` in one database transaction; `{:error, reason}` from
  `fun` rolls everything back (link tokens and outbox rows included).
  """
  @callback transaction((-> {:ok, term()} | {:error, term()})) ::
              {:ok, term()} | {:error, term()}
  @callback create_request(map()) :: {:ok, PasswordResetRequest.t()} | {:error, term()}
  @callback update_request_locked(
              Ecto.UUID.t(),
              (PasswordResetRequest.t() -> {:ok, map()} | {:error, term()})
            ) :: {:ok, PasswordResetRequest.t()} | {:error, term()}
  @doc "The open requests the viewer can handle, archived ones flagged."
  @callback inbox(Ecto.UUID.t()) :: [inbox_entry()]
  @doc "One request the viewer can handle, open or closed (ADR-1030)."
  @callback inbox_entry(Ecto.UUID.t(), Ecto.UUID.t()) :: inbox_entry() | nil
  @doc "ADR-1030: files the request in the viewer's own archive; `:already` if it was."
  @callback archive(Ecto.UUID.t(), Ecto.UUID.t()) :: :ok | :already
  @doc "ADR-1030: takes the request out of the viewer's archive; `:already` if it was not in."
  @callback unarchive(Ecto.UUID.t(), Ecto.UUID.t()) :: :ok | :already
  @callback log(map()) :: :ok
  @callback list_log(pos_integer()) :: [map()]
  @doc "ADR-1030: the log lines of one request, newest first."
  @callback request_log(Ecto.UUID.t()) :: [map()]
  @callback replace_recovery_codes(Ecto.UUID.t(), [binary()]) :: :ok
  @callback count_recovery_codes(Ecto.UUID.t()) :: %{
              total: non_neg_integer(),
              unused: non_neg_integer()
            }
  @callback use_recovery_code(Ecto.UUID.t(), binary(), DateTime.t()) :: :ok | {:error, :invalid}
end
