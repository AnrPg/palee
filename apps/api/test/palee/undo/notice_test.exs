defmodule Palee.Undo.NoticeTest do
  use ExUnit.Case, async: true

  alias Palee.Undo

  @at ~U[2026-11-30 10:00:00.000000Z]

  test "a notice counts as sent once the hold is over" do
    entry = %{notice: true, inserted_at: @at}

    refute Undo.notice_sent?(entry, DateTime.add(@at, 4_999, :millisecond))
    assert Undo.notice_sent?(entry, DateTime.add(@at, Undo.hold_seconds(), :second))
  end

  test "an action that told no one never asks" do
    refute Undo.notice_sent?(%{notice: false, inserted_at: @at}, DateTime.add(@at, 1, :hour))
  end
end
