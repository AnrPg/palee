defmodule Palee.Application.Undo.People.Leads do
  @moduledoc """
  ADR-860: undo in «Ενδιαφερόμενοι»: a lead's details and owner go back to
  what they were (the history keeps both changes). Moves, notes, «Μίλησα»
  and tasks stay: they start follow-ups or are lines of the lead's history.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Leads.StaffLeads
  alias Palee.{Leads, Organizations}

  @fields ~w(name email phone message interests owner_id)a

  @impl true
  def reversible_keys, do: %{"lead.update" => ~w(lead.restore)}

  @doc "Offers a lead's update: `before` and `after_update` are the lead before and after."
  def offer_update(before, after_update) do
    changed = Enum.filter(@fields, &(Map.get(before, &1) != Map.get(after_update, &1)))

    if changed != [] do
      old = values(before, changed)
      new = values(after_update, changed)

      Palee.Undo.offer(%{
        undo: {"lead.restore", %{"id" => before.id, "values" => old, "expect" => new}},
        redo: {"lead.restore", %{"id" => before.id, "values" => new, "expect" => old}},
        label: after_update.name,
        subject: %{"lead_id" => before.id}
      })
    end

    :ok
  end

  @impl true
  def run("lead.restore", %{"id" => id, "values" => values, "expect" => expected}, context)
      when is_map(values) and is_map(expected) do
    with :ok <- Organizations.authorize_capability(context, :manage_leads),
         %{} = lead <- Leads.get(context, id) || {:error, :conflict},
         :ok <- expect(values(lead, Map.keys(expected)) == expected),
         {:ok, _detail} <- StaffLeads.update(context, id, values),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp values(lead, fields) do
    Map.new(fields, fn field ->
      key = to_string(field)
      {key, Map.get(lead, known(key))}
    end)
  end

  defp known(key), do: Enum.find(@fields, &(to_string(&1) == key))
end
