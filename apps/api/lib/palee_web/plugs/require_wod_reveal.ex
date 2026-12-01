defmodule PaleeWeb.Plugs.RequireWodReveal do
  @moduledoc """
  ADR-920: refuses a class WOD's content with 403 `wod_not_open_yet` to a
  member for whom none of its classes is open yet
  (`Palee.Application.ClassWodReveal.workout_open?/3`): a limited package
  opens it once free cancellation ends, and only to people with a place.
  Runs after `RequireWodAccess`, on the actions that hand out a WOD's
  exercises (`/workouts/:id`, its scales and its goals).
  """

  alias Guardian.Plug, as: GuardianPlug
  alias Palee.Application.ClassWodReveal

  def init(opts), do: opts

  def call(%{assigns: %{tenant_context: %{organization_id: _} = context}} = conn, _opts) do
    user = GuardianPlug.current_resource(conn)

    if open?(context, user, conn.path_params["id"]) do
      conn
    else
      conn
      |> PaleeWeb.FallbackController.call({:error, :wod_not_open_yet})
      |> Plug.Conn.halt()
    end
  end

  def call(conn, _opts), do: conn

  # A malformed id is the action's own 404.
  defp open?(context, user, id) do
    case Ecto.UUID.cast(id || "") do
      {:ok, workout_id} -> ClassWodReveal.workout_open?(context, user && user.id, workout_id)
      :error -> true
    end
  end
end
