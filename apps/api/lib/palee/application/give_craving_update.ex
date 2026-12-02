defmodule Palee.Application.GiveCravingUpdate do
  @moduledoc """
  «Δώσε ενημέρωση» (ADR-970): the member says how a craving went, from the
  «Πώς πήγε;» push or the craving's card. One tap records the update; the
  optional line can follow with `annotate/5`. «Ακόμα την έχω» keeps the
  craving open and asks once more (`CravingPolicy.follow_up/3`).
  """

  alias Palee.Application.{BroadcastUserSync, WellnessConsent, WellnessInput}
  alias Palee.Wellness

  def call(%{user_id: user_id} = context, id, params, now \\ DateTime.utc_now()) do
    now = WellnessInput.usec(now)

    with :ok <- WellnessConsent.require(context) do
      context
      |> Wellness.with_context(fn ->
        with %{} = craving <- Wellness.get_craving(id, user_id) || {:error, :not_found},
             {:ok, changes, updates} <-
               Wellness.give_craving_update(
                 craving,
                 WellnessInput.param(params, "outcome"),
                 WellnessInput.param(params, "note"),
                 now
               ) do
          Wellness.record_craving_update(craving, changes, updates)
        end
      end)
      |> broadcast(user_id, "craving_updated")
    end
  end

  @doc "Adds, changes or (blank) removes the line of the update `update_id`."
  def annotate(%{user_id: user_id} = context, id, update_id, params) do
    with :ok <- WellnessConsent.require(context) do
      context
      |> Wellness.with_context(fn ->
        with %{} = craving <- Wellness.get_craving(id, user_id) || {:error, :not_found},
             {:ok, updates} <-
               Wellness.annotate_craving_update(
                 craving,
                 update_id,
                 WellnessInput.param(params, "note")
               ) do
          Wellness.record_craving_update(craving, %{}, updates)
        end
      end)
      |> broadcast(user_id, "craving_updated")
    end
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
