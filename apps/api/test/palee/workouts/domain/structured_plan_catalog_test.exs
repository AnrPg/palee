defmodule Palee.Workouts.Domain.StructuredPlanCatalogTest do
  use ExUnit.Case, async: true

  alias Palee.Workouts.Domain.StructuredPlan.{Catalog, Prescription}

  describe "For Kilos (ADR-880)" do
    test "is a flow of its own, next to For Time" do
      assert Catalog.flow_keys() == ~w(sets for_time for_kilos amrap emom intervals rest)
      assert Catalog.flow?("for_kilos")
    end

    test "counts up like For Time, and only they do" do
      assert Enum.filter(Catalog.flow_keys(), &Catalog.count_up?/1) == ~w(for_time for_kilos)
      refute Catalog.count_up?("unknown")
      refute Catalog.count_up?(nil)
    end

    test "takes For Time's params and add-ons, and is scored by load" do
      assert Catalog.allowed_params("for_kilos") == Catalog.allowed_params("for_time")
      assert Catalog.scores("for_kilos", nil) == ~w(best_load reps)
    end

    test "reads its rounds and cap into the clock" do
      clock =
        Prescription.clock(%{
          "flow" => "for_kilos",
          "params" => %{"rounds" => "5", "cap" => "15"},
          "blocks" => [[]]
        })

      assert %{flow: "for_kilos", count_up: true, rounds: 5, cap_secs: 900, open_ended: false} =
               clock
    end
  end
end
