defmodule Palee.Application.Shop.OrderDocuments do
  @moduledoc """
  The fiscal documents of shop orders (ADR-831): every paid order issues
  its receipt or invoice the way the box chose (ADR-830), and every refund
  credits it, through the same `Palee.Fiscal` layer as package payments, so
  the documents reach the tax authority through the outbox (ADR-243).

    * **What is issued** follows `DocumentChoice`: the box's
      `document_issuance`, the buyer's kept billing details, and what the
      desk asked for this sale (`order.fiscal_request`). Nothing is issued
      while the box's billing details are incomplete, when it chose «Όχι από
      το Palee» or has not chosen.
    * **The lines** are the order's lines with their tax category (the
      snapshot of the sale) and exemption reason (variant, else product);
      the order's discounts stay on their lines. The issue date and the
      payment method are those of the order's Finance payment.
    * **Idempotent**: one document per order (`shop-order:<id>`), one credit
      note per Finance reversal (`shop-refund:<id>`). A receipt replaced by
      an invoice («Μετατροπή σε τιμολόγιο») is credited through the invoice.
    * **Linked**: the document's number goes on the order and on its Finance
      invoice (`fiscal_receipt_ref`), unless staff already typed one (the box
      issued it elsewhere: Palee then issues nothing for that order).
    * **Robust**: `sync/3` runs after each payment and refund commits; a
      failure never undoes the money, it is logged and the hourly
      `ShopOrderSweepJob` (`sync_recent/2`) issues what is missing.
  """

  require Logger

  alias Palee.{Finance, Fiscal, Organizations, Shop}
  alias Palee.Application.Fiscal.PaymentDocuments
  alias Palee.Fiscal.Domain.{BuyerProfilePolicy, DocumentChoice, SaleLines}

  @paid_statuses [:paid, :partially_refunded, :refunded]
  # The hourly retry looks at payments of the last two days.
  @retry_window_seconds 2 * 24 * 3600

  @doc "The idempotency key of an order's document."
  def key(order_id), do: "shop-order:" <> order_id

  @doc """
  Issues what an order is missing: its document once it is paid, and a
  credit note for each refund. Returns `{:ok, %{document: summary | nil,
  credit_notes: n}}` or `{:error, reason}` (logged; the money stands).
  """
  def sync(context, order_or_id, actor_id \\ nil)

  # Always the stored order: its lines, request and reference as committed.
  def sync(context, %{id: id}, actor_id), do: sync(context, id, actor_id)

  def sync(context, order_id, actor_id) when is_binary(order_id) do
    case Fiscal.identity_status(context) do
      %{complete: true, identity: identity} ->
        case Shop.get_order(context, order_id) do
          nil -> {:error, :order_not_found}
          order -> sync(context, identity, order, actor_id)
        end

      _incomplete ->
        {:ok, %{document: nil, credit_notes: 0}}
    end
  rescue
    exception ->
      Logger.error(
        "shop_fiscal_sync_crashed order_id=#{order_id} " <>
          Exception.format(:error, exception, __STACKTRACE__)
      )

      {:error, :fiscal_document_failed}
  end

  @doc """
  `sync/3`, then the order as stored (with its document's reference); the
  given order when the document could not be issued.
  """
  def sync_and_reload(context, order, actor_id \\ nil) do
    case sync(context, order, actor_id) do
      {:ok, _issued} -> Shop.get_order(context, order.id) || order
      {:error, _reason} -> order
    end
  end

  defp sync(context, identity, order, actor_id) do
    lineage = Finance.revenue_lineage(context, Shop.order_source_type(), order.id)

    with {:ok, document} <- issue(context, identity, order, lineage, actor_id),
         {:ok, notes} <- credit_refunds(context, order, document, lineage, actor_id) do
      {:ok, %{document: document && PaymentDocuments.summary(document), credit_notes: notes}}
    else
      {:error, reason} = error ->
        Logger.warning(
          "shop_fiscal_document_not_issued order_id=#{order.id} reason=#{inspect(reason)}"
        )

        error
    end
  end

  @doc """
  Hourly (`ShopOrderSweepJob`): issues the documents and credit notes that
  payments of the last two days are still missing. Payments from before the
  box's billing details last changed are left alone (they were handled
  before Palee issued for the box). Returns how many orders it looked at.
  """
  def sync_recent(context, %DateTime{} = now) do
    case Fiscal.identity_status(context) do
      %{complete: true, identity: identity} ->
        if DocumentChoice.issues?(identity[:document_issuance]),
          do: sync_since(context, identity, now),
          else: 0

      _incomplete ->
        0
    end
  end

  defp sync_since(context, identity, now) do
    from = DateTime.add(now, -@retry_window_seconds, :second)

    from =
      case identity[:updated_at] do
        %DateTime{} = changed -> Enum.max([from, changed], DateTime)
        _none -> from
      end

    context
    |> Shop.list_orders(%{payment_statuses: @paid_statuses, paid_from: from, limit: 1_000})
    |> Enum.reject(&(&1.fiscal_receipt_ref && &1.refunded_cents == 0))
    |> Enum.map(&sync(context, &1, nil))
    |> length()
  end

  # ── The order's document ────────────────────────────────────────────────

  defp issue(_context, _identity, %{payment_status: status}, _lineage, _actor_id)
       when status not in @paid_statuses,
       do: {:ok, nil}

  defp issue(context, identity, order, lineage, actor_id) do
    case Fiscal.document_by_key(context, key(order.id)) do
      %{} = document ->
        link(context, order, document)
        {:ok, document}

      # Staff typed the document the box issued elsewhere: nothing from Palee.
      nil when is_binary(order.fiscal_receipt_ref) and order.fiscal_receipt_ref != "" ->
        {:ok, nil}

      nil ->
        case choose(context, identity, order) do
          :none -> {:ok, nil}
          choice -> issue_new(context, identity, order, lineage, choice, actor_id)
        end
    end
  end

  defp choose(context, identity, order) do
    DocumentChoice.choose(
      identity[:document_issuance],
      buyer_of(context, order.user_id),
      stored_request(order.fiscal_request)
    )
  end

  defp buyer_of(_context, nil), do: nil
  defp buyer_of(context, user_id), do: Fiscal.invoice_buyer(context, {:user, user_id})

  defp issue_new(context, identity, order, lineage, {kind, buyer}, actor_id) do
    with [payment | _] <- lineage.payments || [],
         {:ok, sale} <- SaleLines.lines(items(context, order), identity),
         {:ok, paid} <-
           SaleLines.payment_part(sale, payment.amount_cents, "Order ##{order.number}"),
         {:ok, lines} <- with_surcharge(paid, payment.params || %{}),
         {:ok, document, _mode} <-
           Fiscal.issue(
             context,
             %{
               kind: Atom.to_string(kind),
               issue_date: payment.paid_on,
               currency: order.currency,
               prices_include_tax: true,
               buyer: buyer,
               payment_method: payment_method(order, payment),
               lines: lines,
               source_type: Shop.order_source_type(),
               source_id: order.id,
               idempotency_key: key(order.id)
             },
             actor_id,
             DateTime.utc_now()
           ) do
      link(context, order, document)
      {:ok, document}
    else
      [] -> {:error, :payment_not_found}
      {:error, _reason} = error -> error
    end
  end

  # ADR-264: a card surcharge tapped at the terminal follows the sale's taxes.
  defp with_surcharge(lines, %{"surcharge_cents" => cents} = params)
       when is_integer(cents) and cents > 0 do
    with {:ok, surcharge} <-
           SaleLines.follow_sale(
             lines,
             cents,
             params["surcharge_description"] || "Card surcharge"
           ) do
      {:ok, lines ++ surcharge}
    end
  end

  defp with_surcharge(lines, _params), do: {:ok, lines}

  @doc """
  The sale items of an order's lines (`SaleLines.lines/2`): the tax
  category snapshot of each line and the exemption reason of its variant,
  else its product.
  """
  def items(context, order) do
    reasons = exemption_reasons(context, order.lines)

    Enum.map(order.lines, fn line ->
      SaleLines.shop_order_line_item(line, %{exemption_reason: reasons[line.id]})
    end)
  end

  defp exemption_reasons(context, lines) do
    if Enum.any?(lines, &(&1.tax_class == "exempt")) do
      Map.new(lines, fn line ->
        variant = line.variant_id && Shop.get_variant(context, line.variant_id)
        product = line.product_id && Shop.get_product(context, line.product_id)
        {line.id, reason(variant) || reason(product)}
      end)
    else
      %{}
    end
  end

  defp reason(%{exemption_reason: reason}) when is_binary(reason) and reason != "", do: reason
  defp reason(_none), do: nil

  # Online payments are Finance `other` with the provider kept on the order.
  defp payment_method(%{payment_provider: provider}, %{payment_method: "other"})
       when is_binary(provider),
       do: "online"

  defp payment_method(_order, payment), do: PaymentDocuments.method(payment.payment_method)

  # The number goes where staff and the member already see it.
  defp link(context, order, document) do
    ref = reference(document)

    if is_nil(order.fiscal_receipt_ref) do
      _ = Shop.update_order(context, order.id, %{fiscal_receipt_ref: ref})

      if order.finance_invoice_id,
        do: _ = Finance.set_fiscal_receipt_ref(context, order.finance_invoice_id, ref)
    end

    :ok
  end

  @doc "How an order shows its document: its number (with the series, «R-000012»)."
  def reference(%{number: number}), do: to_string(number)

  # ── Refunds ─────────────────────────────────────────────────────────────

  defp credit_refunds(_context, _order, nil, _lineage, _actor_id), do: {:ok, 0}

  defp credit_refunds(context, order, _document, lineage, actor_id) do
    Enum.reduce_while(lineage.reversals || [], {:ok, 0}, fn reversal, {:ok, count} ->
      case credit(context, order, reversal, actor_id) do
        {:ok, :credited} -> {:cont, {:ok, count + 1}}
        {:ok, :already} -> {:cont, {:ok, count}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp credit(context, order, reversal, actor_id) do
    credit_key = "shop-refund:" <> reversal.id

    with nil <- Fiscal.document_by_key(context, credit_key),
         # ADR-830: a receipt replaced by an invoice is credited through the invoice.
         %{} = document <- Fiscal.current_document(context, key(order.id)) do
      now = DateTime.utc_now()

      case Fiscal.credit(
             context,
             document.id,
             %{amount_cents: reversal.amount_cents},
             reversal.occurred_on || Organizations.local_today(context.organization_id, now),
             credit_key,
             actor_id,
             now,
             reason: "product_return"
           ) do
        {:ok, _note, _mode} -> {:ok, :credited}
        {:error, _reason} = error -> error
      end
    else
      _issued_or_no_document -> {:ok, :already}
    end
  end

  # ── The desk's request ──────────────────────────────────────────────────

  @doc """
  What an order keeps of the desk's request (`PaymentDocuments.fiscal_request/2`):
  string keys, as JSON stores it. Nil for nil.
  """
  def stored(nil), do: nil
  def stored(%{kind: "receipt"}), do: %{"kind" => "receipt"}

  def stored(%{kind: "invoice"} = request) do
    case request[:buyer] do
      buyer when is_map(buyer) ->
        %{"kind" => "invoice", "buyer" => Map.new(buyer, fn {k, v} -> {to_string(k), v} end)}

      _kept ->
        %{"kind" => "invoice"}
    end
  end

  @doc "The request an order keeps, back in `DocumentChoice`'s shape."
  def stored_request(%{"kind" => "invoice", "buyer" => buyer}) when is_map(buyer) do
    buyer =
      BuyerProfilePolicy.fields()
      |> Map.new(&{&1, buyer[Atom.to_string(&1)]})
      |> Map.reject(fn {_key, value} -> value in [nil, ""] end)

    %{kind: "invoice", buyer: buyer}
  end

  def stored_request(%{"kind" => kind}) when kind in ["receipt", "invoice"], do: %{kind: kind}
  def stored_request(_none), do: nil
end
