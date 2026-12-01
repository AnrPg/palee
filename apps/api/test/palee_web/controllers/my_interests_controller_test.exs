defmodule PaleeWeb.MyInterestsControllerTest do
  use PaleeWeb.ConnCase, async: false
  use Oban.Testing, repo: Palee.Repo

  import Palee.TestFixtures

  alias Palee.Application.WorkoutKinds
  alias Palee.Repo
  alias Palee.Workers.ApplyInterestDecisionJob
  alias Palee.Workouts.WorkoutKindCandidate

  defp put_interests(conn, user, body) do
    conn |> recycle() |> put_bearer_token(user) |> put("/api/me/interests", body)
  end

  defp get_interests(conn, user) do
    conn |> recycle() |> put_bearer_token(user) |> get("/api/me/interests") |> json_response(200)
  end

  test "interests start empty, are replaced whole and stay the person's own", %{conn: conn} do
    user = user_fixture()
    other = user_fixture()

    assert %{"interests" => %{"disciplines" => [], "others" => []}} = get_interests(conn, user)

    assert %{
             "interests" => %{
               "disciplines" => [
                 %{"key" => "crossfit", "level" => "advanced"},
                 %{"key" => "yoga", "level" => nil}
               ],
               "others" => [%{"name" => "Padel", "group" => nil, "level" => "beginner"}]
             }
           } =
             conn
             |> put_interests(user, %{
               "disciplines" => [
                 %{"key" => "crossfit", "level" => "advanced"},
                 %{"key" => "yoga", "level" => nil},
                 %{"key" => "crossfit", "level" => "beginner"}
               ],
               "others" => [%{"name" => "Padel", "group" => nil, "level" => "beginner"}]
             })
             |> json_response(200)

    assert %{"interests" => %{"disciplines" => [%{"key" => "running"}], "others" => []}} =
             conn
             |> put_interests(user, %{
               "disciplines" => [%{"key" => "running", "level" => nil}],
               "others" => []
             })
             |> json_response(200)

    assert %{"interests" => %{"disciplines" => [%{"key" => "running"}]}} =
             get_interests(conn, user)

    assert %{"interests" => %{"disciplines" => [], "others" => []}} = get_interests(conn, other)
  end

  test "more than twelve disciplines are fine", %{conn: conn} do
    user = user_fixture()
    keys = Palee.Organizations.Domain.BoxProfilePolicy.disciplines() |> Enum.take(20)

    assert %{"interests" => %{"disciplines" => picked}} =
             conn
             |> put_interests(user, %{
               "disciplines" => Enum.map(keys, &%{"key" => &1, "level" => nil}),
               "others" => []
             })
             |> json_response(200)

    assert length(picked) == 20
  end

  test "unknown disciplines, levels and groups are rejected", %{conn: conn} do
    user = user_fixture()

    for body <- [
          %{"disciplines" => [%{"key" => "knitting"}], "others" => []},
          %{"disciplines" => [%{"key" => "yoga", "level" => "elite"}], "others" => []},
          %{"disciplines" => ["yoga"], "others" => []},
          %{"disciplines" => [], "others" => [%{"name" => "Padel", "group" => "chess"}]},
          %{"disciplines" => [%{"key" => "yoga"}]}
        ] do
      assert %{"code" => "validation_failed"} =
               conn |> put_interests(user, body) |> json_response(422)
    end
  end

  test "«Άλλο» names reach the Palee team's queue as counts, and a decision makes them the discipline",
       %{conn: conn} do
    [first, second] = [user_fixture(), user_fixture()]

    for {user, level} <- [{first, "beginner"}, {second, nil}] do
      conn
      |> put_interests(user, %{
        "disciplines" => [%{"key" => "crossfit", "level" => "advanced"}],
        "others" => [%{"name" => "Τρεξιμο βουνου", "group" => "outdoor", "level" => level}]
      })
      |> json_response(200)
    end

    # Saving again does not count the same person twice.
    conn
    |> put_interests(first, %{
      "disciplines" => [%{"key" => "crossfit", "level" => "advanced"}],
      "others" => [%{"name" => "Τρέξιμο βουνού", "group" => "outdoor", "level" => "beginner"}]
    })
    |> json_response(200)

    candidate = Repo.get_by!(WorkoutKindCandidate, folded: "τρεξιμο βουνου")
    assert candidate.interest_people == 2
    assert candidate.interest_group_votes == %{"outdoor" => 2}
    assert candidate.organization_ids == []

    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    admin = user_fixture()

    assert {:ok, %{status: "aliased"}} =
             WorkoutKinds.decide(
               candidate.id,
               %{"decision" => "alias", "target" => "running"},
               admin.id
             )

    assert_enqueued(
      worker: ApplyInterestDecisionJob,
      args: %{folded: "τρεξιμο βουνου", target: "running"}
    )

    assert :ok =
             ApplyInterestDecisionJob.perform(%Oban.Job{
               args: %{"folded" => "τρεξιμο βουνου", "target" => "running"}
             })

    assert %{
             "interests" => %{
               "disciplines" => [
                 %{"key" => "crossfit", "level" => "advanced"},
                 %{"key" => "running", "level" => "beginner"}
               ],
               "others" => []
             }
           } = get_interests(conn, first)

    assert %{"interests" => %{"disciplines" => [_, %{"key" => "running", "level" => nil}]}} =
             get_interests(conn, second)

    # A person who types a decided name later gets the discipline at once.
    late = user_fixture()

    assert %{
             "interests" => %{
               "disciplines" => [%{"key" => "running", "level" => "advanced"}],
               "others" => []
             }
           } =
             conn
             |> put_interests(late, %{
               "disciplines" => [],
               "others" => [%{"name" => "τρέξιμο βουνού", "group" => nil, "level" => "advanced"}]
             })
             |> json_response(200)
  end

  test "the catalogue has the groups, the additions and the popular keys", %{conn: conn} do
    user = user_fixture()

    conn
    |> put_interests(user, %{
      "disciplines" => [%{"key" => "hyrox", "level" => nil}],
      "others" => []
    })
    |> json_response(200)

    assert %{
             "groups" => [%{"key" => "strength", "items" => [_ | _]} | _],
             "additions" => [],
             "popular" => popular
           } =
             conn
             |> recycle()
             |> put_bearer_token(user)
             |> get("/api/me/interests/catalogue")
             |> json_response(200)

    assert "hyrox" in popular
  end

  test "the first-run is a tour the account completes once", %{conn: conn} do
    user = user_fixture()

    assert %{"completed_tours" => ["first_run"]} =
             conn
             |> put_bearer_token(user)
             |> post("/api/me/tours/first_run/complete")
             |> json_response(200)

    assert %{"completed_tours" => ["first_run"]} =
             conn
             |> recycle()
             |> put_bearer_token(user)
             |> get("/api/auth/me")
             |> json_response(200)
  end
end
