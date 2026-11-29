defmodule Palee.Application.Fiscal.CorporateDocuments do
  @moduledoc """
  ADR-830: a corporate client's period invoice (ADR-098) is also the box's
  legal invoice when the box issues invoices (`invoices` or
  `receipts_and_invoices`) and the client's billing details are kept.

    * Issued once per corporate invoice (`corporate-invoice:<id>`), on
      credit (no payment method): the client pays later, and its payments
      leave no further document.
    * One line: the client's package for the period, the seats billed at
      the unit price, with the package's tax category (ADR-244).
    * Without billing details, or in a box that issues receipts or nothing,
      the corporate invoice stays Finance's own (`:not_issued`); staff see
      that the details are missing on the client.
  """

  require Logger

  alias Palee.{Finance, Fiscal, Organizations}
  alias Palee.Fiscal.Domain.{DocumentChoice, SaleLines}

  @doc """
  `{:ok, document}`, `{:ok, :not_issued}` or `{:error, reason}` for a
  corporate invoice (as Finance returns it).
  """
  def issue(context, invoice, actor_id, %DateTime{} = now) do
    key = "corporate-invoice:" <> invoice.id

    with %{complete: true, identity: identity} <- Fiscal.identity_status(context),
         true <- DocumentChoice.invoices?(identity[:document_issuance]),
         buyer when is_map(buyer) <-
           Fiscal.invoice_buyer(context, {:corporate_client, invoice.corporate_client_id}) do
      case Fiscal.document_by_key(context, key) do
        %{} = document -> {:ok, document}
        nil -> issue_new(context, identity, invoice, buyer, key, actor_id, now)
      end
    else
      _not_issued -> {:ok, :not_issued}
    end
  end

  @doc "Issues the legal invoice of each corporate invoice (daily run); logs failures."
  def issue_all(context, invoices, %DateTime{} = now) do
    Enum.each(invoices, fn invoice ->
      case issue(context, invoice, nil, now) do
        {:ok, _issued} ->
          :ok

        {:error, reason} ->
          Logger.warning(
            "fiscal_document_not_issued corporate_invoice_id=#{invoice.id} reason=#{inspect(reason)}"
          )
      end
    end)
  end

  @doc """
  A voided corporate invoice's legal invoice is credited in full:
  `{:ok, note}`, `{:ok, :no_document}` or `{:error, reason}`. Idempotent.
  """
  def credit(context, invoice, actor_id, %DateTime{} = now) do
    case Fiscal.document_by_key(context, "corporate-invoice:" <> invoice.id) do
      nil ->
        {:ok, :no_document}

      document ->
        today = Organizations.local_today(context.organization_id, now)

        case Fiscal.credit(
               context,
               document.id,
               :all,
               today,
               "corporate-invoice-void:" <> invoice.id,
               actor_id,
               now,
               reason: "billing_error"
             ) do
          {:ok, note, _mode} -> {:ok, note}
          {:error, :already_credited} -> {:ok, :no_document}
          error -> error
        end
    end
  end

  defp issue_new(context, identity, invoice, buyer, key, actor_id, now) do
    with %{} = client <-
           Finance.get_corporate_client(context, invoice.corporate_client_id) ||
             {:error, :not_found},
         package = Finance.get_package(context, client.membership_package_id) || %{},
         {:ok, lines} <-
           SaleLines.lines(
             [
               SaleLines.package_item(package,
                 description: description(package, invoice),
                 quantity: max(invoice.seats_billed, 1),
                 unit_price_cents: unit_price(invoice)
               )
             ],
             identity
           ),
         {:ok, document, _mode} <-
           Fiscal.issue(
             context,
             %{
               kind: "invoice",
               issue_date: invoice.issued_on,
               prices_include_tax: true,
               buyer: buyer,
               payment_method: nil,
               lines: lines,
               source_type: "corporate_invoice",
               source_id: invoice.id,
               idempotency_key: key
             },
             actor_id,
             now
           ) do
      {:ok, document}
    end
  end

  # A seat count of zero bills the agreed total as one line.
  defp unit_price(%{seats_billed: seats, unit_price_cents: unit}) when seats > 0, do: unit
  defp unit_price(invoice), do: invoice.total_cents

  defp description(package, invoice) do
    name = Map.get(package, :name) || invoice.invoice_number || "Membership"
    "#{name} · #{Date.to_iso8601(invoice.period_start)}–#{Date.to_iso8601(invoice.period_end)}"
  end
end
