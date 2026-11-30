defmodule Palee.Repo.Migrations.ShopStockCorrectionReason do
  @moduledoc """
  ADR-860: an undo takes a stock movement back with an adjustment of the
  other sign whose reason is `correction`, so stock reports never read it
  as damage or a loss.
  """

  use Ecto.Migration

  def up do
    execute("ALTER TABLE shop_stock_movements DROP CONSTRAINT shop_stock_movements_reason_check")

    execute("""
    ALTER TABLE shop_stock_movements ADD CONSTRAINT shop_stock_movements_reason_check
    CHECK (kind <> 'adjustment'
           OR reason IN ('recount', 'damage', 'loss', 'return', 'other', 'correction'))
    """)
  end

  def down do
    execute("ALTER TABLE shop_stock_movements DROP CONSTRAINT shop_stock_movements_reason_check")

    execute("""
    ALTER TABLE shop_stock_movements ADD CONSTRAINT shop_stock_movements_reason_check
    CHECK (kind <> 'adjustment' OR reason IN ('recount', 'damage', 'loss', 'return', 'other'))
    NOT VALID
    """)
  end
end
