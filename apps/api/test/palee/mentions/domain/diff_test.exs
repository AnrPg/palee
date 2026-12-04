defmodule Palee.Mentions.Domain.DiffTest do
  use ExUnit.Case, async: true

  alias Palee.Mentions.Domain.Diff

  test "new tokens are added, tokens taken out are dropped, removed tags never come back" do
    next = [%{token: "@[u:a]"}, %{token: "@[u:b]"}, %{token: "@[u:c]"}]

    stored = [
      %{id: 1, token: "@[u:a]", removed_at: nil},
      %{id: 2, token: "@[u:b]", removed_at: ~U[2026-12-04 10:00:00Z]},
      %{id: 3, token: "@[u:d]", removed_at: nil},
      %{id: 4, token: "@[u:e]", removed_at: ~U[2026-12-04 10:00:00Z]}
    ]

    assert {[%{token: "@[u:c]"}], [%{id: 3}]} = Diff.between(next, stored)
  end
end
