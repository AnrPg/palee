defmodule Palee.Application.Undo.People.Contacts do
  @moduledoc """
  ADR-860: undo of a person's number and language saved by staff
  («Επαφές καναλιών»). A contact the save created goes again, as long as the
  person gave no consent on it since; a deleted contact (with its consent
  history) never comes back, so `contact.delete` is not reversible.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Channels.ChannelContacts
  alias Palee.Application.UndoOperations
  alias Palee.{Channels, Leads, Organizations}

  @impl true
  def reversible_keys, do: %{"contact.save" => ~w(contact.restore)}

  @doc "Offers a saved contact: `before` and `after_save` are the stored contacts (or nil)."
  def offer_save(context, {kind, id}, before, after_save) do
    if values(before) != values(after_save) do
      person = %{"kind" => to_string(kind), "id" => id}

      Palee.Undo.offer(%{
        undo:
          {"contact.restore",
           Map.merge(person, %{"values" => values(before), "expect" => values(after_save)})},
        redo:
          {"contact.restore",
           Map.merge(person, %{"values" => values(after_save), "expect" => values(before)})},
        label: label(context, kind, id)
      })
    end

    :ok
  end

  @impl true
  def run("contact.restore", %{"kind" => kind, "id" => id} = args, context)
      when kind in ["user", "lead"] do
    person = {String.to_existing_atom(kind), id}
    current = Channels.find_contact(context, person)

    with :ok <- Organizations.authorize_capability(context, :message_from_box),
         :ok <- expect(values(current) == args["expect"]),
         do: restore(context, person, current, args["values"])
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # The save created it: it goes, unless the person consented on it since.
  defp restore(context, _person, current, nil) do
    with :ok <- expect(Map.get(current, :consents, []) == []),
         :ok <- Channels.delete_contact(context, current.id),
         do: {:ok, %{}}
  end

  defp restore(context, {kind, id}, _current, %{"phone" => phone, "locale" => locale}) do
    params = %{"#{kind}_id" => id, "phone" => phone, "locale" => locale}

    with {:ok, _saved} <- ChannelContacts.save(context, params), do: {:ok, %{}}
  end

  defp values(%{phone_e164: phone, locale: locale}), do: %{"phone" => phone, "locale" => locale}
  defp values(_none), do: nil

  defp label(_context, :user, id), do: UndoOperations.person_label(id)

  defp label(context, :lead, id) do
    case Leads.get(context, id) do
      %{name: name} -> name
      _none -> nil
    end
  end
end
