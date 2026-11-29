defmodule Palee.Repo.Migrations.ShopOrderFiscalRequest do
  @moduledoc """
  ADR-831: a paid shop order issues its fiscal document (receipt or invoice,
  ADR-830). `fiscal_request` keeps what the desk asked for this sale
  (`{"kind": "receipt"}` or `{"kind": "invoice", "buyer": {...}}`), so the
  document issued after the payment, or by the hourly retry, follows it.
  Nil follows the box and the buyer's kept billing details.
  """

  use Ecto.Migration

  def change do
    alter table(:shop_orders) do
      add :fiscal_request, :map
    end
  end
end
