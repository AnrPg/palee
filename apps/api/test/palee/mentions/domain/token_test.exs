defmodule Palee.Mentions.Domain.TokenTest do
  use ExUnit.Case, async: true

  alias Palee.Mentions.Domain.Token

  @a "0f2b6c1e-4a7d-4c55-9a3b-1f0c2d3e4a5b"
  @b "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d"

  test "parses people, boxes, group tags and a class, once each, in order" do
    text =
      "Μπράβο @[u:#{@a}] και @[o:#{@b}]! @[all] @[coaches] @[staff] @[class:#{@b}] ξανά @[u:#{@a}]"

    assert [
             %{kind: :user, id: @a, special: nil},
             %{kind: :organization, id: @b},
             %{kind: :special, special: "all", id: nil, class_id: nil},
             %{kind: :special, special: "coaches"},
             %{kind: :special, special: "staff"},
             %{kind: :special, special: "class", class_id: @b}
           ] = Token.parse(text)
  end

  test "a typed @word or a malformed token is plain text" do
    assert Token.parse("@maria @[u:not-a-uuid] @[everyone] email@x.gr") == []
    assert Token.parse(nil) == []
  end

  test "ids are compared in lower case" do
    assert [%{id: @a, token: "@[u:" <> _}] = Token.parse("@[u:#{String.upcase(@a)}]")
  end

  test "format and parse round-trip" do
    for {kind, value} <- [user: @a, organization: @b, special: "all", class: @b] do
      token = Token.format(kind, value)
      assert [%{token: ^token}] = Token.parse("x #{token} y")
    end
  end

  test "plain text shows today's names, and something readable without one" do
    text = "Με @[u:#{@a}] και @[u:#{@b}] @[all]"
    names = %{"@[u:#{@a}]" => "Ελένη"}

    assert Token.plain_text(text, names) == "Με @Ελένη και @ @all"
  end

  test "count counts each token once" do
    assert Token.count("@[u:#{@a}] @[u:#{@a}] @[all]") == 2
  end
end
