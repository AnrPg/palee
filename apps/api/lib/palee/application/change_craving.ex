defmodule Palee.Application.ChangeCraving do
  @moduledoc """
  The member corrects a craving («Διόρθωσε στοιχεία») or removes it (ADR-159
  §3). «Δώσε ενημέρωση» is `Palee.Application.GiveCravingUpdate`; an outcome
  changed here still joins the craving's timeline the same way (ADR-970), so
  older clients and the timeline never disagree.
  """

  alias Palee.Application.{BroadcastUserSync, LogCraving, WellnessConsent, WellnessInput}
  alias Palee.Wellness

  def update(%{user_id: user_id} = context, id, params, now \\ DateTime.utc_now()) do
    now = WellnessInput.usec(now)

    with :ok <- WellnessConsent.require(context),
         {:ok, changed, previous} <-
           Wellness.with_context(context, fn -> change(id, user_id, params, now) end),
         :ok <- LogCraving.request_support(context, changed, previous) do
      broadcast({:ok, changed}, user_id, "craving_changed")
    end
  end

  defp change(id, user_id, params, now) do
    with %{} = craving <- Wellness.get_craving(id, user_id) || {:error, :not_found},
         {:ok, fields} <- LogCraving.fields(params, now, craving),
         {:ok, occurrence} <- occurrence(craving, params, now),
         {:ok, outcome_fields, updates} <- outcome(craving, fields.outcome, now),
         attrs = fields |> Map.merge(occurrence) |> Map.merge(outcome_fields),
         {:ok, changed} <- Wellness.change_craving(craving, attrs, updates) do
      {:ok, changed, craving.support_requested_at}
    end
  end

  # An unchanged outcome keeps the timeline and the follow-up as they are.
  defp outcome(%{outcome: outcome}, outcome, _now), do: {:ok, %{}, nil}
  defp outcome(_craving, nil, _now), do: {:ok, %{}, nil}

  defp outcome(craving, outcome, now),
    do: Wellness.give_craving_update(craving, outcome, nil, now)

  def delete(%{user_id: user_id} = context, id, now \\ DateTime.utc_now()) do
    now = WellnessInput.usec(now)

    Wellness.with_context(context, fn ->
      case Wellness.get_craving(id, user_id) do
        nil -> {:error, :not_found}
        craving -> Wellness.delete_craving(craving, now)
      end
    end)
    |> broadcast(user_id, "craving_deleted")
  end

  defp occurrence(craving, params, now) do
    WellnessInput.occurrence(
      %{
        "occurred_at" => WellnessInput.param(params, "occurred_at") || craving.occurred_at,
        "occurred_tz" => WellnessInput.param(params, "occurred_tz") || craving.occurred_tz
      },
      now
    )
  end

  defp broadcast({:ok, craving} = result, user_id, reason) do
    BroadcastUserSync.for_user(user_id, ["my_wellbeing"],
      reason: reason,
      payload: %{craving_id: craving.id}
    )

    result
  end

  defp broadcast(error, _user_id, _reason), do: error
end
