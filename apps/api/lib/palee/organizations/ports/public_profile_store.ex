defmodule Palee.Organizations.Ports.PublicProfileStore do
  @moduledoc "Persistence port of gym public profiles (ADR-142)."

  @callback get(context :: map()) :: map() | nil
  @callback upsert(context :: map(), params :: map()) :: {:ok, map()} | {:error, term()}
  @callback create_suggestion(context :: map(), params :: map()) ::
              {:ok, map()} | {:error, term()}
  @callback pending_suggestions() :: [map()]
  @callback resolve_suggestion(id :: String.t(), status :: String.t()) ::
              :ok | {:error, :not_found}

  # Visitors (no session): which published gym a slug or alias names, and the
  # public face of published gyms by id.
  @callback public_box_by_slug(slug :: String.t()) ::
              %{organization_id: String.t(), slug: String.t()} | nil
  @callback public_boxes(organization_ids :: [String.t()]) :: [map()]
  # ADR-221: published, live businesses whose name, brand name or slug holds
  # one of the folded `terms`, word starts first.
  @callback search_public_boxes(terms :: [String.t()], limit :: pos_integer()) :: [map()]
  # ADR-890: how many clients each published, live business has, only for
  # those that chose to show it (the others are absent from the map).
  @callback public_member_counts(organization_ids :: [String.t()]) :: %{
              String.t() => non_neg_integer()
            }
  # ADR-990: which of these businesses show their member count, whoever asks
  # (published or not); in-app surfaces gate their counts on it.
  @callback member_count_shown_ids(organization_ids :: [String.t()]) :: MapSet.t(String.t())
  @callback follower_count_shown_ids(organization_ids :: [String.t()]) :: MapSet.t(String.t())
end
