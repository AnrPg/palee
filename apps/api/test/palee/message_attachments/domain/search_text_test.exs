defmodule Palee.MessageAttachments.Domain.SearchTextTest do
  use ExUnit.Case, async: true

  alias Palee.MessageAttachments.Domain.SearchText

  describe "fold/1" do
    test "ignores case and accents, in Greek, Latin and Cyrillic" do
      assert SearchText.fold("ΆΝΝΑ Κωνσταντίνου") == "αννα κωνσταντινου"
      assert SearchText.fold("Ϊ ϋ ΐ ς") == "ι υ ι σ"
      assert SearchText.fold("Crème Brûlée ÑÇ") == "creme brulee nc"
      assert SearchText.fold("ПРИВЕТ Ёлка") == "привет елка"
    end

    test "keeps one character for one" do
      text = "Άσκηση WOD — Ύπνος 21·15·9 İ"
      assert String.length(SearchText.fold(text)) == String.length(text)
    end

    test "uses the same table as the database" do
      {from, to} = SearchText.fold_table()
      assert String.length(from) == String.length(to)
    end
  end

  describe "normalize_query/1" do
    test "trims, collapses whitespace and keeps 2..100 characters" do
      assert {:ok, "wod 21"} = SearchText.normalize_query("  wod \n 21 ")
      assert {:error, :search_query_too_short} = SearchText.normalize_query(" α ")
      assert {:error, :search_query_too_short} = SearchText.normalize_query(nil)

      assert {:error, :search_query_too_long} =
               SearchText.normalize_query(String.duplicate("α", 101))
    end
  end

  test "like_pattern/1 escapes the wildcards" do
    assert SearchText.like_pattern("50%_a\\b") == "%50\\%\\_a\\\\b%"
  end

  describe "snippet/2" do
    test "marks the match inside a word, whatever its case and accents" do
      assert [
               %{text: "Καλημέρα ", match: false},
               %{text: "Άννα", match: true},
               %{text: ", τι κάνεις;", match: false}
             ] =
               SearchText.snippet("Καλημέρα Άννα, τι κάνεις;", "αννα")

      assert [
               %{text: "Prog", match: false},
               %{text: "ramm", match: true},
               %{text: "ing", match: false}
             ] =
               SearchText.snippet("Programming", "RAMM")
    end

    test "cuts long text at word boundaries around the first match" do
      text = String.duplicate("λέξη ", 30) <> "deadlift " <> String.duplicate("άλλη ", 30)
      parts = SearchText.snippet(text, "dlif")

      assert Enum.any?(parts, &(&1.match and &1.text == "dlif"))
      joined = Enum.map_join(parts, & &1.text)
      assert String.starts_with?(joined, "…")
      assert String.ends_with?(joined, "…")
      assert String.length(joined) < 120
    end

    test "marks every match in the window" do
      parts = SearchText.snippet("row, row, row your boat", "row")
      assert Enum.count(parts, & &1.match) == 3
    end

    test "is nil without a match" do
      assert SearchText.snippet("squat", "bench") == nil
      assert SearchText.snippet(nil, "bench") == nil
    end
  end
end
