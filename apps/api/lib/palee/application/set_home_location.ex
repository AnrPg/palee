defmodule Palee.Application.SetHomeLocation do
  @moduledoc """
  Sets the home location of a person in a gym (Phase 2): the location their
  schedule and Box open on. A person may set their own; staff who manage
  memberships may set anyone's. Only an active location of the gym qualifies;
  `nil` clears it. ADR-860: the change can be undone.
  """

  alias Palee.Application.Undo.People.Access
  alias Palee.{Facility, Organizations}

  def call(context, user_id, location_id) when is_binary(user_id) do
    with :ok <- authorize(context, user_id),
         :ok <- usable_location(context, location_id),
         before = home_location(context, user_id),
         {:ok, membership} <- Organizations.put_home_location(context, user_id, location_id) do
      Access.offer_home_branch(user_id, before, membership.home_location_id)
      {:ok, membership}
    end
  end

  def call(_context, _user_id, _location_id), do: {:error, :not_found}

  defp home_location(context, user_id) do
    case Organizations.membership_summary(context.organization_id, user_id) do
      %{home_location_id: location_id} -> location_id
      _none -> nil
    end
  end

  defp authorize(%{user_id: user_id}, user_id), do: :ok

  defp authorize(context, _user_id) do
    if Organizations.can?(context, :manage_memberships), do: :ok, else: {:error, :forbidden}
  end

  defp usable_location(_context, nil), do: :ok

  defp usable_location(context, location_id) when is_binary(location_id) do
    case Ecto.UUID.cast(location_id) do
      {:ok, id} ->
        case Facility.get_location(context, id) do
          %{archived_at: nil} -> :ok
          _missing_or_archived -> {:error, [location_id: "is not an active location of this gym"]}
        end

      :error ->
        {:error, [location_id: "is invalid"]}
    end
  end

  defp usable_location(_context, _location_id), do: {:error, [location_id: "is invalid"]}
end
