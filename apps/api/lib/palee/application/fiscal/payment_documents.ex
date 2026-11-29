defmodule Palee.Application.Fiscal.PaymentDocuments do
  @moduledoc """
  A recorded payment issues its fiscal document (ADR-262): the money a
  client paid, at the desk or online, gets the legal receipt of the
  business's country in the same use case, so a card payment is always
  tied to its receipt (Greece: ΔΕΔ 1441/2026) and the document reaches the
  tax authority through the outbox (ADR-243).

  * Only once the business's fiscal identity is complete; before that the
    payment keeps Finance's own document only (`:not_configured`).
  * The lines are the invoice's lines with each package's tax category
    (ADR-244). A payment of part of an invoice gets one line per tax group
    of the invoice, in proportion (`SaleLines.payment_part/3`).
  * Idempotent per Finance payment (`finance-payment:<id>`): a retried
    online fulfilment or a replayed desk request returns the same document.
  * A refund or reversal credits that document by the amount given back
    (`credit/5`, idempotent per reversal).
  * ADR-264: a card surcharge the provider added (`received.surcharge_cents`,
    recorded in Finance apart) is on the same receipt, as lines that follow
    the sale's taxes (`received.surcharge_description`); a tip is not on it
    (it is the staff's, not the sale's). A walk-in's sale is a Finance
    stream invoice and payment with no membership, issued the same way.
  """

  require Logger

  alias Palee.{Finance, Fiscal, Organizations}
  alias Palee.Fiscal.Domain.{DocumentChoice, SaleLines}

  @methods %{
    "cash" => "cash",
    "card_manual" => "card",
    "card" => "card",
    "card_terminal" => "card",
    "bank_transfer" => "bank_transfer",
    "online" => "online"
  }

  @doc "The fiscal payment method of a Finance payment method (ADR-831 shop orders too)."
  def method(finance_method), do: Map.get(@methods, finance_method, "other")

  @doc """
  `{:ok, document}`, `{:ok, :not_configured}` or `{:error, reason}` for a
  Finance `received` result (`ReceiveFinancePayment`).
  """
  def issue(context, received, actor_id, %DateTime{} = now) do
    case Fiscal.identity_status(context) do
      %{complete: true, identity: identity} -> issue(context, identity, received, actor_id, now)
      _incomplete -> {:ok, :not_configured}
    end
  end

  defp issue(context, identity, received, actor_id, now) do
    payment = received.payment
    key = "finance-payment:" <> payment.id

    case Fiscal.document_by_key(context, key) do
      %{} = document ->
        {:ok, document}

      nil ->
        case choose(context, identity, received) do
          :none -> {:ok, :not_configured}
          choice -> issue_new(context, identity, received, choice, key, actor_id, now)
        end
    end
  end

  # ADR-830: what the box issues and who asked for an invoice.
  defp choose(context, identity, received) do
    DocumentChoice.choose(
      identity[:document_issuance],
      payer_buyer(context, received[:payer_user_id]),
      received[:fiscal_request]
    )
  end

  @doc """
  ADR-830: before money is taken, whether the sale's document can be
  issued: `:ok` or `{:error, reason}` (`DocumentChoice.check/3`).
  `request` is the payment's own choice (`fiscal_request/2`), nil to follow
  the box and the payer's billing details.
  """
  def check(context, payer_user_id, request \\ nil)

  # A walk-in pays with no account and no kept details; a box that issues
  # only invoices still gets a document for their money (a receipt).
  def check(_context, nil, _request), do: :ok

  def check(context, payer_user_id, request) do
    case Fiscal.identity_status(context) do
      %{complete: true, identity: identity} ->
        DocumentChoice.check(
          identity[:document_issuance],
          payer_buyer(context, payer_user_id),
          request
        )

      _incomplete ->
        :ok
    end
  end

  @doc """
  ADR-830: the document a desk payment asks for (`fiscal_document` of the
  request: `%{"kind" => "receipt" | "invoice", "buyer" => %{...},
  "remember" => true}`), checked: `{:ok, request | nil}` or
  `{:error, reason}`. The buyer is validated before any money is recorded.
  """
  def fiscal_request(_context, nil), do: {:ok, nil}

  def fiscal_request(context, params) when is_map(params) do
    case field(params, :kind) do
      "receipt" ->
        {:ok, %{kind: "receipt"}}

      "invoice" ->
        case field(params, :buyer) do
          buyer when is_map(buyer) and map_size(buyer) > 0 ->
            with {:ok, buyer} <- Fiscal.validate_buyer(context, buyer) do
              {:ok, %{kind: "invoice", buyer: buyer, remember: field(params, :remember) == true}}
            end

          _kept ->
            {:ok, %{kind: "invoice"}}
        end

      _other ->
        {:error, {:invalid_fields, %{"fiscal_document" => "invalid_kind"}}}
    end
  end

  def fiscal_request(_context, _params),
    do: {:error, {:invalid_fields, %{"fiscal_document" => "invalid"}}}

  @doc """
  ADR-830: keeps the billing details typed at the desk when staff ticked
  «Κράτα τα για επόμενες πληρωμές».
  """
  def remember(context, payer_user_id, %{remember: true, buyer: buyer}, actor_id)
      when is_binary(payer_user_id) do
    Fiscal.save_buyer_profile(context, {:user, payer_user_id}, buyer, actor_id)
  end

  def remember(_context, _payer_user_id, _request, _actor_id), do: {:ok, nil}

  defp payer_buyer(_context, nil), do: nil
  defp payer_buyer(context, user_id), do: Fiscal.invoice_buyer(context, {:user, user_id})

  defp issue_new(context, identity, received, {kind, buyer}, key, actor_id, now) do
    payment = received.payment
    invoice = received.invoice

    with {:ok, sale} <-
           SaleLines.finance_invoice(
             invoice,
             Finance.invoice_lines(context, invoice.id),
             taxes(context),
             identity
           ),
         {:ok, paid} <-
           SaleLines.payment_part(
             sale.lines,
             payment.amount_cents,
             received[:description] || invoice.invoice_number || "Payment"
           ),
         {:ok, lines} <- with_surcharge(paid, received),
         {:ok, document, _mode} <-
           Fiscal.issue(
             context,
             %{
               kind: Atom.to_string(kind),
               issue_date: payment.paid_on,
               currency: sale.currency,
               prices_include_tax: true,
               buyer: buyer,
               payment_method: method(payment.payment_method),
               lines: lines,
               source_type: "finance_payment",
               source_id: payment.id,
               idempotency_key: key
             },
             actor_id,
             now
           ) do
      {:ok, document}
    else
      {:error, reason} = error ->
        Logger.warning(
          "fiscal_document_not_issued finance_payment_id=#{payment.id} reason=#{inspect(reason)}"
        )

        error
    end
  end

  # ADR-264: the card surcharge follows the taxes of what it was paid for.
  defp with_surcharge(lines, %{surcharge_cents: cents} = received)
       when is_integer(cents) and cents > 0 do
    with {:ok, surcharge} <-
           SaleLines.follow_sale(
             lines,
             cents,
             received[:surcharge_description] || "Card surcharge"
           ) do
      {:ok, lines ++ surcharge}
    end
  end

  defp with_surcharge(lines, _received), do: {:ok, lines}

  @doc """
  For money recorded at the desk: the payment stays recorded either way;
  `received` gains `fiscal_document` (a summary or nil) and, when the
  document could not be issued, `fiscal_error`. Repeating the same request
  (same idempotency key) issues it.
  """
  def attach(context, received, actor_id) do
    issued = issue(context, received, actor_id, DateTime.utc_now())
    received = Map.drop(received, [:payer_user_id, :fiscal_request])

    case issued do
      {:ok, :not_configured} ->
        Map.put(received, :fiscal_document, nil)

      {:ok, document} ->
        Map.put(received, :fiscal_document, summary(document))

      {:error, reason} ->
        Map.merge(received, %{fiscal_document: nil, fiscal_error: code(reason)})
    end
  end

  @doc """
  A reversal (refund or cancelled payment) of a Finance payment credits
  its fiscal document by the amount given back: `{:ok, credit_note}`,
  `{:ok, :no_document}` when the payment issued none, or `{:error, reason}`.
  Idempotent per reversal (`finance-reversal:<id>`).

  A refund started from the credit-note panel (ADR-265) carries
  `fiscal_credit` (`%{"reason" => ..., "lines" => [...]}`): the note then
  has that reason and, for a partial note, exactly the chosen lines.
  """
  def credit(context, payment_id, reversal, actor_id, %DateTime{} = now) do
    # ADR-830: a receipt replaced by an invoice is credited through the invoice.
    case Fiscal.current_document(context, "finance-payment:" <> payment_id) do
      nil ->
        {:ok, :no_document}

      document ->
        today = Organizations.local_today(context.organization_id, now)
        {requested, opts} = credit_request(reversal)

        case Fiscal.credit(
               context,
               document.id,
               requested,
               today,
               "finance-reversal:" <> reversal.id,
               actor_id,
               now,
               opts
             ) do
          {:ok, note, _mode} ->
            {:ok, note}

          {:error, reason} = error ->
            Logger.warning(
              "fiscal_credit_not_issued finance_payment_id=#{payment_id} reason=#{inspect(reason)}"
            )

            error
        end
    end
  end

  @doc """
  The credit request of a refund's `fiscal_credit` (ADR-265), as stored
  (string keys) or as given (atom keys): the chosen lines or the amount,
  and the reason.
  """
  def credit_request(reversal) do
    fiscal_credit = Map.get(reversal, :fiscal_credit) || %{}
    reason = field(fiscal_credit, :reason)

    requested =
      case field(fiscal_credit, :lines) do
        [_ | _] = lines ->
          Enum.map(lines, &%{position: field(&1, :position), quantity: field(&1, :quantity)})

        _none ->
          %{amount_cents: reversal.amount_cents}
      end

    {requested, if(reason, do: [reason: reason], else: [])}
  end

  defp field(map, key) when is_map(map), do: Map.get(map, key, Map.get(map, Atom.to_string(key)))
  defp field(_other, _key), do: nil

  @doc "Adds `fiscal_credit_note` (or `fiscal_error`) to a desk reversal."
  def attach_credit(context, payment_id, reversal, actor_id) do
    case credit(context, payment_id, reversal, actor_id, DateTime.utc_now()) do
      {:ok, :no_document} ->
        Map.put(reversal, :fiscal_credit_note, nil)

      {:ok, note} ->
        Map.put(reversal, :fiscal_credit_note, summary(note))

      {:error, reason} ->
        Map.merge(reversal, %{fiscal_credit_note: nil, fiscal_error: code(reason)})
    end
  end

  @doc "What a payment's answer shows of its fiscal document."
  def summary(document),
    do: Map.take(document, [:id, :kind, :series, :number, :gross_cents, :currency, :issue_date])

  defp code({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
  defp code({reason, _index, _detail}) when is_atom(reason), do: Atom.to_string(reason)
  defp code(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp code(_reason), do: "fiscal_document_failed"

  # Each package's tax category by its code (invoice lines keep the code).
  defp taxes(context) do
    packages =
      context
      |> Finance.list_packages()
      |> Map.new(fn package ->
        {package.code,
         %{
           tax_category: package[:tax_category],
           exemption_reason: package[:exemption_reason]
         }}
      end)

    %{packages: packages}
  end
end
