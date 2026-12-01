defmodule Palee.Workouts.Ports.WodArchiveStore do
  @moduledoc """
  ADR-920: the person's own arrangement of their «Αρχείο WOD»: folders,
  where they put items, and the items they hid. Account rows: every call
  runs in the person's own session (`app.user_id`).
  """

  @type user_id :: Ecto.UUID.t()

  @callback arrangement(user_id()) :: %{folders: [map()], placements: [map()], hidden: [map()]}
  @callback create_folder(user_id(), map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback update_folder(user_id(), Ecto.UUID.t(), map()) ::
              {:ok, map()} | {:error, :not_found | Ecto.Changeset.t()}
  @callback delete_folder(user_id(), Ecto.UUID.t()) :: :ok | {:error, :not_found}
  @callback place(user_id(), [String.t()], Ecto.UUID.t() | nil, :move | :copy) ::
              :ok | {:error, :not_found}
  @callback unplace(user_id(), [String.t()], Ecto.UUID.t()) :: :ok
  @callback set_hidden(user_id(), [String.t()], boolean()) :: :ok
end
