defmodule Palee.Finance.Domain.PaymentSplit do
  @moduledoc """
  ADR-786: one desk payment that pays several open charges of one person.
  Staff tick the charges and the amount for each; every share settles its
  own charge and leaves its own document, as a payment for one charge does.

  Pure rules: which shares are acceptable and in which order they are
  recorded (the charge that fell due first goes first).
  """

  alias Palee.Finance.Domain.InvoiceLifecycle

  @max_shares 50

  @type share :: %{
          invoice_id: String.t(),
          amount_cents: pos_integer(),
          due: Date.t() | nil,
          made: DateTime.t() | NaiveDateTime.t() | nil
        }

  @doc """
  Checks the shares against the person's own invoices (each with
  `:id`, `:status`, `:balance_due_cents` and a due or issue date) and returns
  them oldest due first. A charge of somebody else counts as not found.

  Shares already recorded by an earlier try of the same request
  (`recorded`, their charge ids) skip the balance check: sending the request
  again replays them instead of refusing a charge they already paid.
  """
  @spec plan([map()], [map()], MapSet.t()) :: {:ok, [share()]} | {:error, term()}
  def plan(shares, invoices, recorded \\ MapSet.new())

  def plan(shares, invoices, recorded) when is_list(shares) and is_list(invoices) do
    by_id = Map.new(invoices, &{to_string(field(&1, :id)), &1})

    with :ok <- check_count(shares),
         {:ok, shares} <- normalize(shares),
         :ok <- check_unique(shares),
         {:ok, shares} <- against(shares, by_id, recorded) do
      {:ok, Enum.sort(shares, &before?/2)}
    end
  end

  def plan(_shares, _invoices, _recorded),
    do: {:error, {:invalid_fields, %{"allocations" => "invalid"}}}

  @doc "The idempotency key of one share, derived from the request's key."
  @spec share_key(String.t(), String.t()) :: String.t()
  def share_key(key, invoice_id), do: "#{key}:#{invoice_id}"

  # The charge that fell due first; on the same day, the one made first.
  defp before?(a, b) do
    case Date.compare(a.due || ~D[9999-12-31], b.due || ~D[9999-12-31]) do
      :lt -> true
      :gt -> false
      :eq -> {made(a.made), a.invoice_id} <= {made(b.made), b.invoice_id}
    end
  end

  defp made(%DateTime{} = at), do: DateTime.to_unix(at, :microsecond)
  defp made(%NaiveDateTime{} = at), do: made(DateTime.from_naive!(at, "Etc/UTC"))
  defp made(_none), do: 0

  defp check_count(shares) when length(shares) in 1..@max_shares, do: :ok
  defp check_count(_shares), do: {:error, {:invalid_fields, %{"allocations" => "count"}}}

  defp normalize(shares) do
    shares
    |> Enum.reduce_while({:ok, []}, fn share, {:ok, acc} ->
      id = field(share, :finance_invoice_id)
      amount = field(share, :amount_cents)

      if is_binary(id) and id != "" and is_integer(amount) and amount > 0 do
        {:cont, {:ok, [%{invoice_id: id, amount_cents: amount} | acc]}}
      else
        {:halt, {:error, {:invalid_fields, %{"allocations" => "invalid"}}}}
      end
    end)
    |> case do
      {:ok, list} -> {:ok, Enum.reverse(list)}
      error -> error
    end
  end

  defp check_unique(shares) do
    ids = Enum.map(shares, & &1.invoice_id)

    if length(Enum.uniq(ids)) == length(ids),
      do: :ok,
      else: {:error, {:invalid_fields, %{"allocations" => "duplicate"}}}
  end

  defp against(shares, by_id, recorded) do
    Enum.reduce_while(shares, {:ok, []}, fn share, {:ok, acc} ->
      case Map.fetch(by_id, share.invoice_id) do
        :error ->
          {:halt, {:error, :not_found}}

        {:ok, invoice} ->
          if MapSet.member?(recorded, share.invoice_id) do
            {:cont, {:ok, acc ++ [entry(share, invoice)]}}
          else
            case check_invoice(invoice, share.amount_cents) do
              :ok -> {:cont, {:ok, acc ++ [entry(share, invoice)]}}
              error -> {:halt, error}
            end
          end
      end
    end)
  end

  defp entry(share, invoice),
    do: Map.merge(share, %{due: due(invoice), made: field(invoice, :inserted_at)})

  defp check_invoice(invoice, amount) do
    status = to_string(field(invoice, :status))
    balance = field(invoice, :balance_due_cents) || 0

    cond do
      status not in InvoiceLifecycle.blocking_invoice_statuses() ->
        case InvoiceLifecycle.validate_payment_application(status, amount, balance) do
          :ok -> {:error, :invoice_not_issued}
          error -> error
        end

      amount > balance ->
        {:error, :payment_exceeds_invoice_balance}

      true ->
        :ok
    end
  end

  defp due(invoice) do
    Enum.find_value([:due_date, :issue_date, :service_period_start], &date(field(invoice, &1)))
  end

  defp date(%Date{} = day), do: day
  defp date(%DateTime{} = at), do: DateTime.to_date(at)
  defp date(%NaiveDateTime{} = at), do: NaiveDateTime.to_date(at)

  defp date(text) when is_binary(text) do
    case Date.from_iso8601(String.slice(text, 0, 10)) do
      {:ok, day} -> day
      _error -> nil
    end
  end

  defp date(_value), do: nil

  defp field(map, key) when is_map(map), do: Map.get(map, key, Map.get(map, to_string(key)))
  defp field(_value, _key), do: nil
end
