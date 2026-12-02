defmodule Palee.Application.AuthorizeAthleteWorkoutRead do
  @moduledoc """
  Who may read one of the provider's workouts (`/workouts/:id` and its
  scales). Members and staff read the provider's published WODs (other
  rules, ADR-551 access and ADR-920 reveal, guard those). Someone who is
  only an athlete there does not browse the provider's library: they read
  the workouts assigned to them, which is how the «Αρχείο WOD» and the
  workout player open an assigned WOD.
  """

  alias Palee.Organizations.Domain.{MembershipPolicy, TenantAuthorization}
  alias Palee.Workouts

  @non_athlete_roles MembershipPolicy.roles() -- [:athlete]

  @spec call(map(), Ecto.UUID.t() | nil, Ecto.UUID.t()) :: :ok | {:error, :forbidden}
  def call(context, user_id, workout_id) do
    cond do
      TenantAuthorization.any_role?(context, @non_athlete_roles) -> :ok
      is_binary(user_id) and Workouts.workout_assigned_to?(context, workout_id, user_id) -> :ok
      true -> {:error, :forbidden}
    end
  end
end
