defmodule Palee.Fiscal.Domain.DocumentChoice do
  @moduledoc """
  Which document money received leaves (ADR-830). Pure.

  The box chooses what it issues (`document_issuance` of its identity):

    * `"receipts"` – a receipt, never an invoice;
    * `"invoices"` – an invoice to the buyer; a sale with no billing details
      cannot start (`check/3`). If money a provider already took has none
      (an automatic renewal of someone who removed them), the law still
      asks for a document: it gets a receipt;
    * `"receipts_and_invoices"` – a receipt, unless the buyer has billing
      details (kept, or typed for this payment): then an invoice. Staff may
      give a receipt for one payment of a buyer who has billing details;
    * `"none"` or nil – the box issues its documents elsewhere (or has not
      chosen yet): Palee issues nothing.

  A request for one payment is `%{kind: "receipt"}`,
  `%{kind: "invoice", buyer: buyer}` or nil (follow the box and the
  buyer's billing details).
  """

  @issuances ~w(receipts invoices receipts_and_invoices none)

  @type choice :: {:receipt, nil} | {:invoice, map()} | :none

  def issuances, do: @issuances

  @doc "Whether the box issues invoices at all."
  def invoices?(issuance), do: issuance in ["invoices", "receipts_and_invoices"]

  @doc "Whether Palee issues anything for the box."
  def issues?(issuance), do: issuance in ["receipts", "invoices", "receipts_and_invoices"]

  @doc """
  The document of one payment: `{:receipt, nil}`, `{:invoice, buyer}` or
  `:none`. `profile_buyer` is the buyer's kept billing details as an
  invoice buyer (nil when none).
  """
  @spec choose(String.t() | nil, map() | nil, map() | nil) :: choice()
  def choose(issuance, profile_buyer, request \\ nil)

  def choose(issuance, _profile_buyer, _request) when issuance not in @issuances, do: :none
  def choose("none", _profile_buyer, _request), do: :none
  def choose("receipts", _profile_buyer, _request), do: {:receipt, nil}

  def choose("invoices", profile_buyer, request) do
    case buyer(request, profile_buyer) do
      nil -> {:receipt, nil}
      buyer -> {:invoice, buyer}
    end
  end

  def choose("receipts_and_invoices", profile_buyer, request) do
    cond do
      kind(request) == "receipt" -> {:receipt, nil}
      buyer = buyer(request, profile_buyer) -> {:invoice, buyer}
      true -> {:receipt, nil}
    end
  end

  @doc """
  Before money is taken: `:ok`, or the reason the sale cannot go ahead.

    * `:billing_details_required` – the box issues only invoices and the
      buyer has no billing details;
    * `:invoices_not_issued` – an invoice was asked of a box that issues
      only receipts (or nothing);
    * `:receipts_not_issued` – a receipt was asked of a box that issues
      only invoices.
  """
  def check(issuance, profile_buyer, request \\ nil) do
    cond do
      kind(request) == "invoice" and not invoices?(issuance) ->
        {:error, :invoices_not_issued}

      kind(request) == "receipt" and issuance == "invoices" ->
        {:error, :receipts_not_issued}

      issuance == "invoices" and is_nil(buyer(request, profile_buyer)) ->
        {:error, :billing_details_required}

      true ->
        :ok
    end
  end

  defp buyer(request, profile_buyer) do
    case request do
      %{buyer: buyer} when is_map(buyer) and map_size(buyer) > 0 -> buyer
      _other -> if kind(request) == "receipt", do: nil, else: profile_buyer
    end
  end

  defp kind(%{kind: kind}), do: kind
  defp kind(_request), do: nil
end
