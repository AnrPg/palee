defmodule Palee.Application.Undo.People.Contacts do
  @moduledoc """
  ADR-860: undo of a person's number and language saved by staff
  («Επαφές καναλιών»). A contact the save created goes off the person again
  (kept, without the person, when messages went to it); an old number
  comes back. Either only while the contact's consents are as the save left
  them (a consent given since was given for the number of then). A deleted
  contact (with its consent history) never comes back, so `contact.delete`
  is not reversible.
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
        label: label(context, kind, id),
        subject: %{"#{kind}_id" => id}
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

  # The save created it: the number goes off the person. It holds no
  # consent (the expected values say so: one given since is a conflict).
  # Messages that went to it stay with their costs: the contact is then only
  # taken off the person (nothing finds it or sends to it) and the redo
  # brings the same contact back; without history it is deleted.
  defp restore(context, _person, current, nil) do
    with :ok <- expect(consents(current) == []),
         {:ok, _removed_or_deleted} <-
           Channels.withdraw_contact(context, current.id, DateTime.utc_now()),
         do: {:ok, %{}}
  end

  defp restore(context, {kind, id}, _current, %{"phone" => phone, "locale" => locale}) do
    params = %{"#{kind}_id" => id, "phone" => phone, "locale" => locale}

    with {:ok, _saved} <- ChannelContacts.save(context, params), do: {:ok, %{}}
  end

  # The number, the language and the consents as they stand: a consent given
  # or withdrawn since the save (it was given for the number of then) is a
  # change since, so it never carries over to the number the undo restores.
  defp values(%{phone_e164: phone, locale: locale} = contact),
    do: %{"phone" => phone, "locale" => locale, "consents" => consents(contact)}

  defp values(_none), do: nil

  defp consents(contact) do
    contact
    |> Map.get(:consents, [])
    |> Enum.map(fn consent ->
      [
        consent.channel,
        consent.purpose,
        consent.granted_at && DateTime.to_iso8601(consent.granted_at),
        consent.withdrawn_at && DateTime.to_iso8601(consent.withdrawn_at)
      ]
    end)
    |> Enum.sort()
  end

  defp label(_context, :user, id), do: UndoOperations.person_label(id)

  defp label(context, :lead, id) do
    case Leads.get(context, id) do
      %{name: name} -> name
      _none -> nil
    end
  end
end
