defmodule Palee.Application.UpdateCheckInRules do
  @moduledoc """
  «Ρυθμίσεις › Check-in» (ADR-155, decision 6): validates and saves the
  owner's rules, then carries out what a change of personal-code mode
  requires (`MemberCodePolicy.on_change/2`): going back to rotating codes
  revokes every static code and the Wallet cards that carry it.
  """

  alias Palee.Application.MemberCodes
  alias Palee.Application.Undo.Values
  alias Palee.Facility
  alias Palee.Facility.Domain.MemberCodePolicy

  def call(context, attrs, now \\ DateTime.utc_now()) do
    before = Facility.check_in_rules(context)

    with {:ok, rules} <- Facility.update_check_in_rules(context, attrs) do
      case MemberCodePolicy.on_change(before, rules) do
        :revoke_static_codes ->
          {:ok, _counts} = MemberCodes.revoke_all(context, now)

        :none ->
          offer_undo(before, rules, attrs)
      end

      {:ok, rules}
    end
  end

  # ADR-860: revoked codes and Wallet cards stay revoked, so a change that
  # revoked them, or whose undo would, is not offered.
  defp offer_undo(before, rules, attrs) do
    if MemberCodePolicy.on_change(rules, before) == :none do
      keys = Enum.filter(Map.keys(rules), &changed?(attrs, &1))
      Values.offer_edit("check_in.settings", %{}, before, rules, keys, nil)
    end
  end

  defp changed?(attrs, key), do: Map.has_key?(attrs, key) or Map.has_key?(attrs, to_string(key))
end
