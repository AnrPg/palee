defmodule Palee.Fiscal.Domain.DocumentChoiceTest do
  @moduledoc "ADR-830: which document a payment leaves, from the box's choice and the buyer."
  use ExUnit.Case, async: true

  alias Palee.Fiscal.Domain.DocumentChoice

  @buyer %{name: "Acme ΑΕ", tax_id: "094014201"}
  @typed %{name: "Other ΙΚΕ", tax_id: "090000045"}

  test "nothing from Palee when the box issues none, or has not chosen (ζ)" do
    assert DocumentChoice.choose("none", @buyer) == :none
    assert DocumentChoice.choose(nil, @buyer) == :none
    assert DocumentChoice.choose("whatever", @buyer) == :none
  end

  test "receipts: always a receipt" do
    assert DocumentChoice.choose("receipts", @buyer, %{kind: "invoice", buyer: @typed}) ==
             {:receipt, nil}
  end

  test "receipts and invoices: an invoice to whoever has billing details (1A)" do
    assert DocumentChoice.choose("receipts_and_invoices", nil) == {:receipt, nil}
    assert DocumentChoice.choose("receipts_and_invoices", @buyer) == {:invoice, @buyer}

    assert DocumentChoice.choose("receipts_and_invoices", @buyer, %{kind: "receipt"}) ==
             {:receipt, nil}

    assert DocumentChoice.choose("receipts_and_invoices", nil, %{kind: "invoice", buyer: @typed}) ==
             {:invoice, @typed}

    assert DocumentChoice.choose("receipts_and_invoices", @buyer, %{
             kind: "invoice",
             buyer: @typed
           }) ==
             {:invoice, @typed}
  end

  test "invoices: an invoice; money taken without details still leaves a receipt" do
    assert DocumentChoice.choose("invoices", @buyer) == {:invoice, @buyer}
    assert DocumentChoice.choose("invoices", nil) == {:receipt, nil}
  end

  test "check/3 stops a sale that cannot get its document (β)" do
    assert DocumentChoice.check("invoices", nil) == {:error, :billing_details_required}
    assert DocumentChoice.check("invoices", @buyer) == :ok
    assert DocumentChoice.check("invoices", nil, %{kind: "invoice", buyer: @typed}) == :ok

    assert DocumentChoice.check("invoices", @buyer, %{kind: "receipt"}) ==
             {:error, :receipts_not_issued}

    assert DocumentChoice.check("receipts", nil, %{kind: "invoice", buyer: @typed}) ==
             {:error, :invoices_not_issued}

    assert DocumentChoice.check("receipts_and_invoices", nil) == :ok
    assert DocumentChoice.check(nil, nil) == :ok
  end

  test "invoices?/1 and issues?/1" do
    assert DocumentChoice.invoices?("invoices") and
             DocumentChoice.invoices?("receipts_and_invoices")

    refute DocumentChoice.invoices?("receipts") or DocumentChoice.invoices?(nil)
    assert DocumentChoice.issues?("receipts")
    refute DocumentChoice.issues?("none") or DocumentChoice.issues?(nil)
  end
end
