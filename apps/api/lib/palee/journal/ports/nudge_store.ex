defmodule Palee.Journal.Ports.NudgeStore do
  @moduledoc """
  ADR-1000: what Journal reminders, the Feed card, «Η εβδομάδα σου» and the
  Palee tier read and write. Personal rows are owner-only under RLS, so the
  facade runs each call in the person's session; `users_at_local_hour/4`
  and the weekly themes are platform data.
  """

  @type user_id :: Ecto.UUID.t()

  @callback frequency(user_id()) :: String.t()
  @callback put_frequency(user_id(), String.t()) :: {:ok, String.t()} | {:error, term()}
  @callback list_nudges(user_id(), Date.t()) :: [map()]
  @callback record_push(map()) :: {:ok, map()} | {:error, :already_sent | term()}
  @callback put_card(user_id(), Date.t(), String.t(), String.t() | nil) ::
              :ok | {:error, term()}
  @callback dismiss_card(user_id(), Date.t(), DateTime.t()) :: :ok
  @callback activity(DateTime.t(), pos_integer()) :: [%{at: DateTime.t(), source: String.t()}]
  @callback post_count() :: non_neg_integer()
  @callback notes_between(user_id(), DateTime.t(), DateTime.t(), pos_integer()) :: [map()]
  @callback recent_poster_names(user_id(), DateTime.t(), pos_integer()) :: [String.t()]
  @callback users_at_local_hour(0..23, DateTime.t(), user_id() | nil, pos_integer()) :: [map()]
  @callback theme_for(Date.t()) :: map() | nil
  @callback list_themes(Date.t(), pos_integer()) :: [map()]
  @callback put_theme(map()) :: {:ok, map()} | {:error, term()}
  @callback delete_theme(Ecto.UUID.t()) :: :ok | {:error, :not_found}
end
