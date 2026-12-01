defmodule Palee.Workouts.Domain.WodArchiveItemTest do
  use ExUnit.Case, async: true

  alias Palee.Workouts.Domain.WodArchiveItem

  @a "11111111-1111-1111-1111-111111111111"
  @b "22222222-2222-2222-2222-222222222222"

  test "keys name class WODs, programme WODs and done workouts" do
    assert WodArchiveItem.valid_key?(WodArchiveItem.class_key(@a, @b))
    assert WodArchiveItem.valid_key?(WodArchiveItem.assigned_key(@a))
    assert WodArchiveItem.valid_key?("done:benchmark:fran")
    assert WodArchiveItem.valid_key?("done:title:πρωινό τρέξιμο")
    refute WodArchiveItem.valid_key?("class:#{@a}")
    refute WodArchiveItem.valid_key?("done:")
    refute WodArchiveItem.valid_key?("other:#{@a}")
  end

  test "parse_keys refuses empty, malformed and too many keys" do
    assert {:ok, [_one]} = WodArchiveItem.parse_keys(["ASSIGNED:#{@a}", "assigned:#{@a}"])
    assert :error = WodArchiveItem.parse_keys([])
    assert :error = WodArchiveItem.parse_keys(["nope"])
    assert :error = WodArchiveItem.parse_keys(List.duplicate("done:x", 2) ++ ["done:y"], 1)
  end

  test "pick 12B: after the class only the WOD done, all of them with none" do
    assert WodArchiveItem.class_workouts([@a, @b], [], @b, true) == [@b]
    assert WodArchiveItem.class_workouts([@a, @b], [], nil, true) == [@a, @b]
    assert WodArchiveItem.class_workouts([@a, @b], [], @b, false) == [@a, @b]
  end
end
