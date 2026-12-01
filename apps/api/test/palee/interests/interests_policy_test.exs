defmodule Palee.Interests.Domain.InterestsPolicyTest do
  use ExUnit.Case, async: true

  alias Palee.Interests.Domain.InterestsPolicy

  @opts [
    known: ~w(crossfit yoga running),
    groups: ~w(combat aquatic),
    fold: &Palee.Workouts.Domain.WorkoutKinds.fold/1,
    name: &Palee.Workouts.Domain.WorkoutKinds.label/1
  ]

  defp normalize(params), do: InterestsPolicy.normalize(params, @opts)

  test "keeps the person's order, a level per discipline, and drops duplicates" do
    assert {:ok,
            %{
              disciplines: ["yoga", "crossfit"],
              levels: %{"yoga" => "advanced"},
              others: []
            }} =
             normalize(%{
               "disciplines" => [
                 %{"key" => "yoga", "level" => "advanced"},
                 %{"key" => "crossfit", "level" => nil},
                 %{"key" => "yoga", "level" => "beginner"}
               ],
               "others" => []
             })
  end

  test "«Άλλο» names fold together and keep an optional group" do
    assert {:ok, %{others: [%{name: "Πάντελ", folded: "παντελ", group: nil, level: "beginner"}]}} =
             normalize(%{
               "disciplines" => [],
               "others" => [
                 %{"name" => "  Πάντελ ", "group" => nil, "level" => "beginner"},
                 %{"name" => "παντέλ", "group" => "combat", "level" => nil}
               ]
             })
  end

  test "there is no limit on disciplines" do
    known = Enum.map(1..80, &"d#{&1}")

    assert {:ok, %{disciplines: picked}} =
             InterestsPolicy.normalize(
               %{"disciplines" => Enum.map(known, &%{"key" => &1}), "others" => []},
               Keyword.put(@opts, :known, known)
             )

    assert length(picked) == 80
  end

  test "rejects unknown keys, levels and groups, short names and missing lists" do
    for params <- [
          %{"disciplines" => [%{"key" => "chess"}], "others" => []},
          %{"disciplines" => ["yoga"], "others" => []},
          %{"disciplines" => [%{"key" => "yoga", "level" => "elite"}], "others" => []},
          %{"disciplines" => [], "others" => [%{"name" => "x"}]},
          %{"disciplines" => [], "others" => [%{"name" => "padel", "group" => "chess"}]},
          %{"disciplines" => []},
          %{"others" => []}
        ] do
      assert {:error, [_ | _]} = normalize(params), inspect(params)
    end

    many = Enum.map(1..31, &%{"name" => "name #{&1}"})
    assert {:error, [others: "at most 30"]} = normalize(%{"disciplines" => [], "others" => many})
  end

  test "a decided «Άλλο» becomes its discipline; the person's own level wins" do
    {:ok, interests} =
      normalize(%{
        "disciplines" => [%{"key" => "yoga", "level" => "advanced"}],
        "others" => [
          %{"name" => "Yoga flow", "level" => "beginner"},
          %{"name" => "Trail", "level" => "intermediate"},
          %{"name" => "Padel"}
        ]
      })

    assert %{
             disciplines: ["yoga", "running"],
             levels: %{"yoga" => "advanced", "running" => "intermediate"},
             others: [%{name: "Padel"}]
           } =
             InterestsPolicy.resolve_others(interests, %{
               "yoga flow" => "yoga",
               "trail" => "running"
             })
  end

  test "new «Άλλο» names are the ones the person did not have before" do
    previous = %{others: [%{folded: "padel"}]}
    next = %{others: [%{folded: "padel"}, %{folded: "sumo"}]}
    assert [%{folded: "sumo"}] = InterestsPolicy.new_others(previous, next)
  end
end
