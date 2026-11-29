defmodule Palee.Application.ReceiveFinancePaymentSplit do
  @moduledoc """
  ADR-786: staff record one payment that pays several open charges of one
  person. Each ticked charge gets its own share, recorded oldest due first
  through `ReceiveFinancePayment`, so every share settles its charge and
  leaves its own document (one receipt per charge, as for a single payment).

  Every share is checked before any money is recorded. Each share carries a
  key derived from the request's key, so sending the same request again
  after a failure records only what is still missing.
  """

  alias Palee.Application.ReceiveFinancePayment
  alias Palee.Finance
  alias Palee.Finance.Domain.PaymentSplit

  @shared ["payment_method", "paid_on", "notes", "currency", "fiscal_document"]

  def call(context, user_id, admin_id, params) do
    params = Map.new(params, fn {key, value} -> {to_string(key), value} end)

    with {:ok, profile} <- member_profile(context, user_id),
         {:ok, shares} <-
           PaymentSplit.plan(params["allocations"], profile.invoices, recorded(profile, params)),
         {:ok, received} <- record(context, user_id, admin_id, params, shares) do
      {:ok,
       %{
         received: received,
         amount_cents: Enum.sum(Enum.map(shares, & &1.amount_cents)),
         replayed: Enum.all?(received, &Map.get(&1, :replayed, false))
       }}
    end
  end

  defp member_profile(context, user_id) do
    case Finance.get_member_profile(context, user_id) do
      %{invoices: _invoices} = profile -> {:ok, profile}
      nil -> {:error, :not_found}
    end
  end

  # Charges an earlier try of this same request already paid (same share key).
  defp recorded(profile, %{"idempotency_key" => key}) when is_binary(key) do
    keys =
      profile
      |> Map.get(:payments, [])
      |> Enum.flat_map(fn payment ->
        case Map.get(payment, :params) do
          %{"idempotency_key" => share_key} when is_binary(share_key) -> [share_key]
          _none -> []
        end
      end)
      |> MapSet.new()

    profile.invoices
    |> Enum.map(&to_string(&1.id))
    |> Enum.filter(&MapSet.member?(keys, PaymentSplit.share_key(key, &1)))
    |> MapSet.new()
  end

  defp recorded(_profile, _params), do: MapSet.new()

  defp record(context, user_id, admin_id, params, shares) do
    shared = Map.take(params, @shared)

    shares
    |> Enum.reduce_while({:ok, []}, fn share, {:ok, done} ->
      body =
        Map.merge(shared, %{
          "amount_cents" => share.amount_cents,
          "finance_invoice_id" => share.invoice_id,
          "idempotency_key" => PaymentSplit.share_key(params["idempotency_key"], share.invoice_id)
        })

      case ReceiveFinancePayment.call(context, user_id, admin_id, body) do
        {:ok, received} -> {:cont, {:ok, [received | done]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, done} -> {:ok, Enum.reverse(done)}
      error -> error
    end
  end
end
