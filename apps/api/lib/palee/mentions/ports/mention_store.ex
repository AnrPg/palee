defmodule Palee.Mentions.Ports.MentionStore do
  @moduledoc """
  Persistence port for @mentions (ADR-1040). Calls run in the session the
  facade opens: a box's texts in the box's scope, a person's texts and the
  tagged person's own rows in the person's scope.
  """

  alias Palee.Mentions.{Mention, PlatformSetting}

  @type id :: Ecto.UUID.t()

  @callback list_for_source(source_kind :: String.t(), source_id :: id()) :: [Mention.t()]
  @callback insert(attrs :: map()) :: {:ok, Mention.t()} | {:error, Ecto.Changeset.t()}
  @callback delete_ids([id()]) :: :ok
  @callback delete_for_source(source_kind :: String.t(), source_id :: id()) :: [Mention.t()]

  @doc "The ids of the session person's own active tags in one text."
  @callback mine_in_source(user_id :: id(), source_kind :: String.t(), source_id :: id()) ::
              [id()]

  @doc """
  ADR-1040 guest view: the person's own active tags in box texts of `kinds`
  written since `since` (`source_kind`, `source_id`, `organization_id`).
  """
  @callback tags_of_since(user_id :: id(), kinds :: [String.t()], since :: DateTime.t()) :: [
              map()
            ]

  @doc "«Με αναφέρουν»: the club and profile posts `person_id` is tagged in, newest tag first."
  @callback tagged_posts(person_id :: id(), before :: DateTime.t() | nil, limit :: pos_integer()) ::
              [%{source_kind: String.t(), source_id: id(), tagged_at: DateTime.t()}]

  @doc "Marks the session person's own row removed; the text it is in, or nil."
  @callback untag(mention_id :: id()) :: map() | nil

  @doc "The tokens their people removed, by text, for texts of one kind."
  @callback removed_tokens(source_kind :: String.t(), [id()]) :: %{id() => MapSet.t()}

  @doc "Of these people, those who admit a tag from the session's person."
  @callback admitting([id()]) :: [id()]

  @doc "How many `@all` the person wrote since, and when the latest one was."
  @callback all_written_since(author_id :: id(), since :: DateTime.t()) ::
              {non_neg_integer(), DateTime.t() | nil}

  @doc "The session person's own active mentions in texts of these kinds, newest first."
  @callback mentions_of_me(
              user_id :: id(),
              [String.t()],
              before :: DateTime.t() | nil,
              pos_integer()
            ) ::
              [Mention.t()]

  @callback get_platform_setting() :: PlatformSetting.t() | nil
  @callback put_platform_setting(attrs :: map()) ::
              {:ok, PlatformSetting.t()} | {:error, Ecto.Changeset.t()}
end
