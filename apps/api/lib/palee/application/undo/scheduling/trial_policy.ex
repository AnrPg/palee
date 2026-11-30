defmodule Palee.Application.Undo.Scheduling.TrialPolicy do
  @moduledoc """
  ADR-860: undo of the trial settings saved: the values before come back,
  while the settings still read as the save left them.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Trials, as: TrialUseCases
  alias Palee.{Trials, Undo}
  alias Palee.Trials.TrialPolicy, as: Policy

  def reversible_keys, do: %{"trial_policy.update" => ~w(trial_policy.fields)}

  @doc "The settings as the undo stores them (JSON)."
  def snapshot(policy) do
    Map.new(Policy.editable_fields(), fn field ->
      {Atom.to_string(field), Map.get(policy, field)}
    end)
  end

  def offer_update(before, updated) do
    if before != updated do
      Undo.offer(%{
        undo: {"trial_policy.fields", %{set: before, expect: updated}},
        redo: {"trial_policy.fields", %{set: updated, expect: before}},
        label: nil
      })
    end

    :ok
  end

  def run("trial_policy.fields", %{"set" => set, "expect" => expected}, context) do
    with :ok <- expect(snapshot(Trials.policy(context)) == expected),
         {:ok, _policy} <- TrialUseCases.update_policy(context, set),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
