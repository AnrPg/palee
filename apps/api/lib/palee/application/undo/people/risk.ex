defmodule Palee.Application.Undo.People.Risk do
  @moduledoc """
  ADR-860: undo in «Σε κίνδυνο»: «Το είδα» (hidden until a day) goes back
  to the day before. «Μίλησα» stays: its line in the member's history
  cannot be taken back.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Retention.MembersAtRisk
  alias Palee.Organizations

  @impl true
  def reversible_keys, do: %{"member.risk_snooze" => ~w(member.risk_snooze_set)}

  @impl true
  def run("member.risk_snooze_set", %{"user_id" => user_id} = args, context) do
    with :ok <- Organizations.authorize_capability(context, :view_members_at_risk),
         {:ok, _risk} <-
           MembersAtRisk.set_snooze(context, user_id, args["until"], args["expect"]),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
