defmodule PaleeWeb.Plugs.RequireAthleteAssignment do
  @moduledoc """
  Lets an athlete read a workout only when it is assigned to them
  (`Palee.Application.AuthorizeAthleteWorkoutRead`); members and staff pass.
  Runs first on the actions that hand out a WOD's exercises.
  """

  alias Guardian.Plug, as: GuardianPlug
  alias Palee.Application.AuthorizeAthleteWorkoutRead

  def init(opts), do: opts

  def call(%{assigns: %{tenant_context: %{organization_id: _} = context}} = conn, _opts) do
    user = GuardianPlug.current_resource(conn)

    case Ecto.UUID.cast(conn.path_params["id"] || "") do
      # A malformed id is the action's own 404.
      :error ->
        conn

      {:ok, workout_id} ->
        case AuthorizeAthleteWorkoutRead.call(context, user && user.id, workout_id) do
          :ok -> conn
          error -> conn |> PaleeWeb.FallbackController.call(error) |> Plug.Conn.halt()
        end
    end
  end

  def call(conn, _opts), do: conn
end
