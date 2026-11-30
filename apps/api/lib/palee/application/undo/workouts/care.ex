defmodule Palee.Application.Undo.Workouts.Care do
  @moduledoc """
  ADR-860: undo in the care of members: an injury healed or reopened (each
  the other's undo; both stay on the injury's timeline, as when staff do
  them by hand), a box metric reset (its own ADR-462 undo, so the reset row
  stays in the history; done again with its first moment) and a coaching
  relationship started (ended again while nothing it brought changed; doing
  it again starts a new one).

  A coach's self-assignment told the box's owners and admins: undone, each
  of them gets one correction (the same notification, marked `undone`);
  done again after that, they are told again, as the first time.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [allowed: 2, offer: 3, offer: 4]

  alias Palee.Application.{
    ChangeInjury,
    ManageCoachingRelationships,
    MarkInjuryHealed,
    ResetAnalyticsMetric,
    StaffInjuryAccess,
    UndoAnalyticsMetricReset,
    UndoOperations
  }

  alias Palee.{Coaching, Community, Pantheon, Wellbeing}
  alias Palee.Pantheon.FitnessSettingsStore

  @roles_changed [:not_a_coach, :not_a_client, :only_athletes_self_assigned]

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

  # Done again, the reset keeps its own moment: the same baseline comes back.
  def offer_reset(reset) do
    offer(
      {"metric.reset_undo", %{id: reset.id}},
      {"metric.reset", %{metric_key: reset.metric_key, reset_at: reset.reset_at}},
      reset.metric_key,
      %{id: reset.id}
    )
  end

  def offer_relationship_started(context, relationship) do
    self? = relationship.coach_user_id == context.user_id

    offer(
      {"coaching_relationship.end",
       %{
         id: relationship.id,
         snapshot: snapshot(context, relationship.coach_user_id, relationship.client_user_id),
         told: told(context, self?, relationship.coach_user_id)
       }},
      {"coaching_relationship.create",
       %{
         coach_user_id: relationship.coach_user_id,
         client_user_id: relationship.client_user_id,
         self: self?
       }},
      UndoOperations.person_label(relationship.client_user_id),
      %{id: relationship.id, person_user_id: relationship.client_user_id}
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

  def run("metric.reset", %{"metric_key" => key} = args, context) do
    at = reset_at(args["reset_at"])

    with {:ok, reset} <- ResetAnalyticsMetric.call(context, :organization, key, at),
         do: {:ok, %{"id" => reset.id}}
  end

  # Ended by someone else, or squads or the fitness card changed since (the
  # end would take them away): a conflict.
  def run("coaching_relationship.end", %{"id" => id} = args, context) when is_binary(id) do
    with :ok <- allowed(context, [:assign_coaches, :manage_coaching]),
         %{} = relationship <- active(context, id) || {:error, :conflict},
         :ok <-
           expect(
             args["snapshot"] ==
               snapshot(context, relationship.coach_user_id, relationship.client_user_id)
           ),
         {:ok, _ended} <- ManageCoachingRelationships.finish(context, id) do
      told = Enum.filter(List.wrap(args["told"]), &is_binary/1)

      if told != [] do
        ManageCoachingRelationships.notify_undone(
          context,
          relationship.coach_user_id,
          relationship.client_user_id,
          told
        )
      end

      {:ok, %{"notify" => told != []}}
    end
  end

  def run("coaching_relationship.create", args, context) do
    coach_id = args["coach_user_id"]
    client_id = args["client_user_id"]

    # Done again, managers are told again only when the undo corrected them.
    self? = args["self"] == true and coach_id == context.user_id
    notify? = args["notify"] == true

    result =
      if self?,
        do: ManageCoachingRelationships.self_assign(context, client_id, notify: notify?),
        else: ManageCoachingRelationships.assign(context, coach_id, client_id)

    case result do
      {:ok, relationship} ->
        {:ok,
         %{
           "id" => relationship.id,
           "snapshot" => snapshot(context, coach_id, client_id),
           "told" => if(self? and notify?, do: told(context, true, coach_id), else: [])
         }}

      # Roles changed since: they can no longer coach and be coached.
      {:error, reason} when reason in @roles_changed ->
        {:error, :conflict}

      error ->
        error
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ───────────────────────────────────────────────────────────────

  # Gone or out of reach since: refused, never someone else's injury.
  defp changeable(context, id) do
    Wellbeing.with_tenant_context(context, fn ->
      StaffInjuryAccess.changeable(context, id)
    end)
  end

  defp told(context, true, coach_id),
    do: ManageCoachingRelationships.managers_told(context, coach_id)

  defp told(_context, false, _coach_id), do: []

  defp active(context, id) do
    context
    |> Coaching.list_relationships(%{})
    |> Enum.find(&(&1.id == id and is_nil(Map.get(&1, :ended_at))))
  end

  # What ending the relationship also takes away: the client's place in the
  # coach's PT squads and the box's choice for their fitness card.
  defp snapshot(context, coach_id, client_id) do
    squads =
      context
      |> Community.squad_memberships_of(client_id)
      |> Enum.filter(&(&1.coach_id == coach_id))
      |> Enum.map(&{&1.channel_id, &1.source, &1.role})
      |> Enum.sort()

    override =
      Pantheon.with_tenant_context(context, fn ->
        FitnessSettingsStore.get_override(context.organization_id, client_id)
      end)

    [squads, override]
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp reset_at(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, at, _offset} -> at
      _invalid -> DateTime.utc_now()
    end
  end

  defp reset_at(_value), do: DateTime.utc_now()

  defp date(%Date{} = date), do: Date.to_iso8601(date)
  defp date(value), do: value
end
