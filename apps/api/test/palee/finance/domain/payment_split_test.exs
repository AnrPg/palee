defmodule Palee.Finance.Domain.PaymentSplitTest do
  @moduledoc "ADR-786: one payment, a share per ticked charge."
  use ExUnit.Case, async: true

  alias Palee.Finance.Domain.PaymentSplit

  @invoices [
    %{id: "dec", status: "issued", balance_due_cents: 3_500, due_date: ~D[2026-11-28]},
    %{id: "nov", status: "partially_paid", balance_due_cents: 2_000, due_date: ~D[2026-10-28]},
    %{
      id: "pt",
      status: "overdue",
      balance_due_cents: 3_000,
      due_date: nil,
      issue_date: ~D[2026-11-20]
    },
    %{id: "paid", status: "paid", balance_due_cents: 0, due_date: ~D[2026-09-28]},
    %{id: "void", status: "void", balance_due_cents: 900, due_date: ~D[2026-09-01]}
  ]

  defp share(id, cents), do: %{"finance_invoice_id" => id, "amount_cents" => cents}

  test "records the charge that fell due first, first" do
    assert {:ok, shares} =
             PaymentSplit.plan(
               [share("dec", 3_500), share("pt", 500), share("nov", 2_000)],
               @invoices
             )

    assert Enum.map(shares, &{&1.invoice_id, &1.amount_cents}) == [
             {"nov", 2_000},
             {"pt", 500},
             {"dec", 3_500}
           ]
  end

  test "refuses more than a charge still owes, a closed charge or one of somebody else" do
    assert {:error, :payment_exceeds_invoice_balance} =
             PaymentSplit.plan([share("nov", 2_001)], @invoices)

    assert {:error, :invoice_already_paid} = PaymentSplit.plan([share("paid", 100)], @invoices)
    assert {:error, :invoice_void} = PaymentSplit.plan([share("void", 100)], @invoices)
    assert {:error, :not_found} = PaymentSplit.plan([share("elsewhere", 100)], @invoices)
  end

  test "refuses an empty, repeated or malformed split" do
    assert {:error, {:invalid_fields, _}} = PaymentSplit.plan([], @invoices)

    assert {:error, {:invalid_fields, %{"allocations" => "duplicate"}}} =
             PaymentSplit.plan([share("nov", 100), share("nov", 100)], @invoices)

    assert {:error, {:invalid_fields, _}} = PaymentSplit.plan([share("nov", 0)], @invoices)
    assert {:error, {:invalid_fields, _}} = PaymentSplit.plan(nil, @invoices)
  end

  test "derives one key per charge from the request's key" do
    assert PaymentSplit.share_key("k1", "nov") == "k1:nov"
  end
end
