defmodule Palee.Application.Fiscal.BillingDetails do
  @moduledoc """
  ADR-830: the billing details («Στοιχεία τιμολόγησης») of the people and
  companies a box invoices, and the receipt a buyer wants as an invoice.

    * A member keeps theirs in their own settings at the box, or staff type
      them at the desk; a corporate client's are kept on the client.
    * The answer always says which documents the box issues
      (`document_issuance`), so a screen shows billing details only where
      the box issues invoices, and whether the ΑΦΜ look-up can fill them
      in (`lookup`: the box's AADE registry connection is active).
    * «Μετατροπή σε τιμολόγιο»: a receipt becomes an invoice (its credit
      note and the invoice, one step, `Fiscal.convert_to_invoice/6`), only
      in a box that issues invoices.
  """

  alias Palee.Application.Fiscal.FiscalRegistry
  alias Palee.{Fiscal, Organizations}
  alias Palee.Fiscal.Domain.{BuyerProfilePolicy, DocumentChoice}

  @doc "`%{document_issuance, lookup, profile}` of a member of the box."
  def for_user(context, user_id), do: answer(context, {:user, user_id})

  @doc """
  ADR-831: `%{document_issuance, lookup, profile: nil}` for a walk-in's sale
  at the desk (no member, no kept details).
  """
  def for_walk_in(context),
    do: %{
      document_issuance: Fiscal.document_issuance(context),
      lookup: lookup_available?(context),
      profile: nil
    }

  @doc "`%{document_issuance, lookup, profile}` of a corporate client."
  def for_corporate_client(context, client_id),
    do: answer(context, {:corporate_client, client_id})

  @doc "Keeps a member's (or a client's) billing details; the answer as `for_user/2`."
  def save(context, owner, params, actor_id) do
    with :ok <- invoices_issued(context),
         {:ok, _profile} <- Fiscal.save_buyer_profile(context, owner, params, actor_id) do
      {:ok, answer(context, owner)}
    end
  end

  @doc "Forgets the billing details: the next documents are receipts."
  def delete(context, owner) do
    :ok = Fiscal.delete_buyer_profile(context, owner)
    {:ok, answer(context, owner)}
  end

  @doc """
  The billing details AADE's registry holds for a Greek ΑΦΜ, in the shape
  of a buyer (`name`, `tax_id`, `tax_office`, `street`, `building_number`,
  `postal_code`, `city`, `country_code`): `{:ok, %{buyer: buyer}}` or the
  registry's errors.
  """
  def lookup(context, tax_id) do
    with {:ok, %{business: business}} <- FiscalRegistry.lookup(context, tax_id) do
      {:ok,
       %{
         buyer:
           %{
             name: business[:legal_name] || business[:trade_name],
             tax_id: business[:tax_id],
             tax_office: business[:tax_office],
             street: business[:street],
             building_number: business[:building_number],
             postal_code: business[:postal_code],
             city: business[:city],
             country_code: "GR"
           }
           |> Map.reject(fn {_key, value} -> value in [nil, ""] end)
       }}
    end
  end

  @doc """
  «Μετατροπή σε τιμολόγιο» of receipt `document_id` for `params["buyer"]`:
  `{:ok, %{credit_note, invoice}}` or `{:error, reason}`.
  """
  def convert(context, document_id, params, actor_id, now \\ DateTime.utc_now()) do
    with :ok <- invoices_issued(context),
         buyer when is_map(buyer) <- field(params, :buyer) || {:error, :invalid_buyer},
         {:ok, buyer} <- Fiscal.validate_buyer(context, buyer) do
      Fiscal.convert_to_invoice(
        context,
        document_id,
        buyer,
        Organizations.local_today(context.organization_id, now),
        actor_id,
        now
      )
    end
  end

  @doc "Whether a document can still become an invoice (the box's documents panel)."
  def convertible?(context, document) do
    document.kind == "receipt" and DocumentChoice.invoices?(Fiscal.document_issuance(context)) and
      is_nil(Fiscal.replacement(context, document)) and
      Fiscal.credit_notes(context, document.id) == []
  end

  defp answer(context, owner) do
    %{
      document_issuance: Fiscal.document_issuance(context),
      lookup: lookup_available?(context),
      profile: context |> Fiscal.buyer_profile(owner) |> BuyerProfilePolicy.public()
    }
  end

  defp lookup_available?(context) do
    match?(%{connection: %{status: "active"}}, FiscalRegistry.connection(context))
  end

  defp invoices_issued(context) do
    if DocumentChoice.invoices?(Fiscal.document_issuance(context)),
      do: :ok,
      else: {:error, :invoices_not_issued}
  end

  defp field(map, key) when is_map(map), do: Map.get(map, key, Map.get(map, Atom.to_string(key)))
  defp field(_other, _key), do: nil
end
