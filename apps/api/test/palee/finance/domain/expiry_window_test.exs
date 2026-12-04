defmodule Palee.Finance.Domain.ExpiryWindowTest do
  use ExUnit.Case, async: true

  alias Palee.Finance.Domain.ExpiryWindow

  @today ~D[2026-12-04]

  test "the window is 7 days" do
    assert ExpiryWindow.days() == 7
  end

  test "the last day counts as expiring when it is 7 days away or closer" do
    assert ExpiryWindow.expiring?(@today, @today)
    assert ExpiryWindow.expiring?(~D[2026-12-11], @today)
    refute ExpiryWindow.expiring?(~D[2026-12-12], @today)
    refute ExpiryWindow.expiring?(~D[2026-12-24], @today)
  end

  test "staff dashboards plan 15 days ahead" do
    assert ExpiryWindow.planning_days() == 15
  end

  test "days left within the window" do
    assert ExpiryWindow.within?(0)
    assert ExpiryWindow.within?(7)
    refute ExpiryWindow.within?(8)
  end
end
