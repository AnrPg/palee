defmodule Palee.Application.Undo.Workouts.Care do
  @moduledoc """
  ADR-860: undo in the care of members: an injury healed or reopened (each
  the other's undo; both stay on the injury's timeline, as when staff do
  them by hand), a box metric reset (its own ADR-462 undo, so the reset row
  stays in the history) and a coaching relationship started (ended again;
  doing it again starts a new one).
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [offer: 3]

  alias Palee.Application.{
    ChangeInjury,
    ManageCoachingRelationships,
    MarkInjuryHealed,
    ResetAnalyticsMetric,
    StaffInjuryAccess,
    UndoAnalyticsMetricReset,
    UndoOperations
  }

  alias Palee.{Coaching, Wellbeing}

  @impl true
  def reversible_keys do
    %{
      "injury.heal" => ~w(injury.reopen injury.heal),
      "injury.reopen" => ~w(injury.heal injury.reopen),
      "metric.reset" => ~w(metric.reset_undo metric.reset),
      "coaching_relationship.create" => ~w(coaching_relationship.end coaching_relationship.create)
    }
  end

  # ── Offers (from the routes' controller actions) ──────────────────────────

  def offer_healed(injury) do
    offer(
      {"injury.reopen", %{id: injury.id}},
      {"injury.heal", %{id: injury.id, healed_on: date(injury.healed_on)}},
      UndoOperations.person_label(injury.user_id)
    )
  end

  def offer_reopened(injury, healed_on) do
    offer(
      {"injury.heal", %{id: injury.id, healed_on: date(healed_on)}},
      {"injury.reopen", %{id: injury.id}},
      UndoOperations.person_label(injury.user_id)
    )
  end

  @doc "The injury as it is now (`nil` when out of reach), before a change."
  def injury(context, id) do
    case changeable(context, id) do
      {:ok, injury} -> injury
      _error -> nil
    end
  end

  def offer_reset(reset) do
    offer(
      {"metric.reset_undo", %{id: reset.id}},
      {"metric.reset", %{metric_key: reset.metric_key}},
      reset.metric_key
    )
  end

  def offer_relationship_started(context, relationship) do
    offer(
      {"coaching_relationship.end", %{id: relationship.id}},
      {"coaching_relationship.create",
       %{
         coach_user_id: relationship.coach_user_id,
         client_user_id: relationship.client_user_id,
         self: relationship.coach_user_id == context.user_id
       }},
      UndoOperations.person_label(relationship.client_user_id)
    )
  end

  # ── Operations ────────────────────────────────────────────────────────────

  @impl true
  def run("injury.reopen", %{"id" => id}, context) do
    with {:ok, injury} <- changeable(context, id),
         :ok <- expect(injury.status == "healed"),
         {:ok, _injury} <- ChangeInjury.reopen(context, context.user_id, id),
         do: {:ok, %{}}
  end

  def run("injury.heal", %{"id" => id} = args, context) do
    with {:ok, injury} <- changeable(context, id),
         :ok <- expect(injury.status == "active"),
         {:ok, _injury} <-
           MarkInjuryHealed.call(context, context.user_id, id, %{
             "healed_on" => args["healed_on"]
           }),
         do: {:ok, %{}}
  end

  # A reset undone since (by hand, on the analytics page) is a change.
  def run("metric.reset_undo", %{"id" => id}, context) do
    case UndoAnalyticsMetricReset.call(context, :organization, id) do
      {:ok, _reset} -> {:ok, %{}}
      {:error, reason} when reason in [:already_undone, :not_found] -> {:error, :conflict}
      error -> error
    end
  end

  def run("metric.reset", %{"metric_key" => key}, context) do
    with {:ok, reset} <- ResetAnalyticsMetric.call(context, :organization, key),
         do: {:ok, %{"id" => reset.id}}
  end

  def run("coaching_relationship.end", %{"id" => id}, context) when is_binary(id) do
    with :ok <- expect(active?(context, id)),
         {:ok, _ended} <- ManageCoachingRelationships.finish(context, id),
         do: {:ok, %{}}
  end

  def run("coaching_relationship.create", args, context) do
    coach_id = args["coach_user_id"]
    client_id = args["client_user_id"]

    result =
      if args["self"] == true and coach_id == context.user_id,
        do: ManageCoachingRelationships.self_assign(context, client_id),
        else: ManageCoachingRelationships.assign(context, coach_id, client_id)

    with {:ok, relationship} <- result, do: {:ok, %{"id" => relationship.id}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ───────────────────────────────────────────────────────────────

  # Gone or out of reach since: a conflict, never someone else's injury.
  defp changeable(context, id) do
    Wellbeing.with_tenant_context(context, fn ->
      case StaffInjuryAccess.changeable(context, id) do
        {:ok, injury} -> {:ok, injury}
        {:error, :not_found} -> {:error, :conflict}
        error -> error
      end
    end)
  end

  defp active?(context, id) do
    context
    |> Coaching.list_relationships(%{})
    |> Enum.any?(&(&1.id == id and is_nil(Map.get(&1, :ended_at))))
  end

  defp date(%Date{} = date), do: Date.to_iso8601(date)
  defp date(value), do: value
end
