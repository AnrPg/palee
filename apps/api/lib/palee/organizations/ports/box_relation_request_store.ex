defmodule Palee.Organizations.Ports.BoxRelationRequestStore do
  @moduledoc """
  ADR-871: where requests for another relation with a box are kept. Every
  call runs inside the caller's scope (`BoxRelationRequestStore.with_scope/2`):
  the box's (`organization_id`) for its requests, the person's (`user_id`)
  for their own. Requests come back as plain maps.
  """

  @type request :: map()

  @doc "Creates a request (`requested`, or `scheduled`/`applied` when no answer is needed)."
  @callback create(map()) :: {:ok, request()} | {:error, term()}

  @callback get(Ecto.UUID.t()) :: request() | nil

  @doc "The person's open request (`requested` or `scheduled`) at the box in scope, or nil."
  @callback open_for(Ecto.UUID.t()) :: request() | nil

  @doc "Requests of the box in scope waiting for staff, oldest first."
  @callback list_requested() :: [request()]

  @doc "Scheduled requests of the box in scope whose day came by `today`."
  @callback list_due(Date.t()) :: [request()]

  @doc """
  The person's open requests across boxes, by organization id. Runs in the
  person's own scope (no box).
  """
  @callback open_by_organization(Ecto.UUID.t(), [Ecto.UUID.t()]) :: %{
              optional(Ecto.UUID.t()) => request()
            }

  @doc """
  Moves an open request on under a row lock; `from` lists the statuses it
  may be in (`{:error, :box_relation_request_closed}` otherwise).
  """
  @callback transition(Ecto.UUID.t(), [String.t()], map()) :: {:ok, request()} | {:error, term()}
end
