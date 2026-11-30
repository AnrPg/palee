defmodule PaleeWeb.Undo.WorkoutsUndoTest do
  @moduledoc """
  ADR-860, workouts and training: each reversible action done through the
  API, «Αναίρεση» puts it back, «Επανάληψη» does it again, and a change by
  someone else in between refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  import Ecto.Query

  alias Palee.{AnalyticsHelpers, Organizations, Repo}
  alias Palee.Organizations.OrganizationMembership

  setup %{conn: conn} do
    owner = admin_fixture(%{nickname: "undo_owner"})
    other = admin_fixture(%{nickname: "undo_other"})
    member = user_fixture(%{role: :member, nickname: "undo_member"})

    {:ok, organization} =
      Organizations.create_organization(%{name: "Undo Box #{System.unique_integer([:positive])}"})

    AnalyticsHelpers.add_membership(organization, owner, :owner)
    AnalyticsHelpers.add_membership(organization, other, :admin)
    AnalyticsHelpers.add_membership(organization, member, :member)
    {:ok, context} = Organizations.resolve_tenant_context(owner, organization.slug)

    %{
      owner: put_bearer_token(conn, owner),
      other: put_bearer_token(conn, other),
      owner_user: owner,
      other_user: other,
      member: member,
      organization: organization,
      context: context,
      admin: "/api/org/#{organization.slug}/admin",
      staff: "/api/org/#{organization.slug}/staff",
      me: "/api/org/#{organization.slug}/me",
      as: fn user -> put_bearer_token(conn, user) end
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp offered(conn) do
    [value] = get_resp_header(conn, "x-palee-undo")
    value |> URI.decode() |> Jason.decode!()
  end

  defp undo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(status)

  defp redo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(status)

  defp get_json(conn, path), do: conn |> recycle() |> get(path) |> json_response(200)

  # ── Library folders ────────────────────────────────────────────────────

  defp folders(ctx), do: get_json(ctx.owner, "#{ctx.admin}/workout-folders")["folders"]
  defp folder_named(ctx, name), do: Enum.find(folders(ctx), &(&1["name"] == name))

  test "a folder made, renamed and deleted comes back", ctx do
    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workout-folders", %{name: "Engine"})
    %{"id" => id} = json_response(conn, 201)
    assert %{"action" => "workout_folder.create", "label" => "Engine"} = offered(conn)

    undo(ctx)
    assert folder_named(ctx, "Engine") == nil
    redo(ctx)
    assert %{"id" => new_id} = folder_named(ctx, "Engine")
    refute new_id == id

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workout-folders/#{new_id}", %{name: "Engine 2"})
    |> json_response(200)

    undo(ctx)
    assert folder_named(ctx, "Engine")
    redo(ctx)
    assert folder_named(ctx, "Engine 2")

    # A WOD inside goes back in with the folder.
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workouts/#{workout.id}/library", %{folder_id: new_id})
    |> json_response(200)

    conn = send_json(ctx.owner, :delete, "#{ctx.admin}/workout-folders/#{new_id}")
    assert response(conn, 204)
    assert %{"action" => "workout_folder.delete"} = offered(conn)

    undo(ctx)
    assert %{"id" => back_id} = folder_named(ctx, "Engine 2")

    assert %{"folder_id" => ^back_id} =
             get_json(ctx.owner, "#{ctx.admin}/workouts/#{workout.id}")["workout"]

    redo(ctx)
    assert folder_named(ctx, "Engine 2") == nil
  end

  test "a folder renamed by someone else since is not renamed back", ctx do
    %{"id" => id} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: "Strength"})
      |> json_response(201)

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workout-folders/#{id}", %{name: "Strength A"})
    |> json_response(200)

    ctx.other
    |> send_json(:patch, "#{ctx.admin}/workout-folders/#{id}", %{name: "Strength B"})
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert folder_named(ctx, "Strength B")
  end

  # ── Workout types ──────────────────────────────────────────────────────

  test "a box type renamed or hidden comes back", ctx do
    %{"workout_kind" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-kinds", %{label: "Sled day", family: "functional"})
      |> json_response(201)

    conn =
      send_json(ctx.owner, :patch, "#{ctx.admin}/workout-kinds/#{id}", %{
        label: "Sled work",
        hidden: true
      })

    assert json_response(conn, 200)
    assert %{"action" => "workout_type.update", "label" => "Sled work"} = offered(conn)

    kind = fn ->
      get_json(ctx.owner, "#{ctx.admin}/workout-kinds")["box"] |> Enum.find(&(&1["id"] == id))
    end

    undo(ctx)
    assert %{"label" => "Sled day", "status" => "active"} = kind.()
    redo(ctx)
    assert %{"label" => "Sled work", "status" => "hidden"} = kind.()
  end

  # ── Videos ─────────────────────────────────────────────────────────────

  defp video(ctx, id),
    do: get_json(ctx.owner, "#{ctx.admin}/videos")["videos"] |> Enum.find(&(&1["id"] == id))

  test "a video made, published, edited and archived comes back", ctx do
    conn =
      send_json(ctx.owner, :post, "#{ctx.admin}/videos", %{
        title: "Hip mobility",
        video_url: "https://videos.example/hips"
      })

    %{"video" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "video.create", "label" => "Hip mobility"} = offered(conn)

    undo(ctx)
    assert video(ctx, id)["archived_at"]
    redo(ctx)
    assert video(ctx, id)["archived_at"] == nil

    ctx.owner
    |> send_json(:post, "#{ctx.admin}/videos/#{id}/publish", %{published: true})
    |> json_response(200)

    undo(ctx)
    assert video(ctx, id)["published_at"] == nil
    redo(ctx)
    assert video(ctx, id)["published_at"]

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/videos/#{id}", %{title: "Hips"})
    |> json_response(200)

    undo(ctx)
    assert video(ctx, id)["title"] == "Hip mobility"
    redo(ctx)
    assert video(ctx, id)["title"] == "Hips"

    ctx.owner |> send_json(:post, "#{ctx.admin}/videos/#{id}/archive") |> json_response(200)
    undo(ctx)
    assert video(ctx, id)["archived_at"] == nil
    redo(ctx)
    assert video(ctx, id)["archived_at"]
  end

  test "a video edited by someone else since keeps their edit", ctx do
    %{"video" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/videos", %{
        title: "Core",
        video_url: "https://videos.example/core"
      })
      |> json_response(201)

    ctx.owner |> send_json(:patch, "#{ctx.admin}/videos/#{id}", %{title: "Core A"})
    ctx.other |> send_json(:patch, "#{ctx.admin}/videos/#{id}", %{title: "Core B"})

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert video(ctx, id)["title"] == "Core B"
  end

  # ── WODs ───────────────────────────────────────────────────────────────

  defp admin_workout(ctx, id) do
    case ctx.owner |> recycle() |> get("#{ctx.admin}/workouts/#{id}") do
      %{status: 200} = conn -> json_response(conn, 200)["workout"]
      _missing -> nil
    end
  end

  defp in_library?(ctx, id),
    do: Enum.any?(get_json(ctx.owner, "#{ctx.admin}/workouts")["workouts"], &(&1["id"] == id))

  test "a new draft leaves the library and comes back; an edited one stays", ctx do
    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workouts", %{})
    %{"draft" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "workout.create"} = offered(conn)

    undo(ctx)
    refute in_library?(ctx, id)
    assert admin_workout(ctx, id)
    assert %{"done" => %{"action" => "workout.create"}} = redo(ctx)
    assert in_library?(ctx, id)

    %{"draft" => %{"id" => second}} =
      ctx.owner |> send_json(:post, "#{ctx.admin}/workouts", %{}) |> json_response(201)

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workouts/#{second}/draft", %{
      title: "Edited",
      expected_source_revision: 0
    })
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert in_library?(ctx, second)
  end

  test "a duplicate and a copy leave the library and come back", ctx do
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context, title: "Murphish"})

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workouts/#{workout.id}/duplicate")
    %{"draft" => %{"id" => copy_id}} = json_response(conn, 201)
    assert %{"action" => "workout.duplicate"} = offered(conn)

    undo(ctx)
    refute in_library?(ctx, copy_id)
    redo(ctx)
    assert in_library?(ctx, copy_id)

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workouts/#{workout.id}/copy", %{})
    %{"workout" => %{"id" => filed_id}} = json_response(conn, 201)
    assert %{"action" => "workout.copy"} = offered(conn)

    undo(ctx)
    refute in_library?(ctx, filed_id)
    redo(ctx)
    assert in_library?(ctx, filed_id)
  end

  test "a copy that a day, an assignment and a programme use since keeps working", ctx do
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context, title: "Cindy"})

    %{"workout" => %{"id" => copy_id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workouts/#{workout.id}/copy", %{})
      |> json_response(201)

    day = Date.add(Organizations.local_today(ctx.organization.id), 2)

    ctx.owner
    |> send_json(:put, "#{ctx.admin}/schedule/day-workouts", %{
      date: day,
      master_workout_id: copy_id
    })
    |> json_response(200)

    # The day's WOD is undoable too (classes area); this test reaches the copy.
    Repo.update_all(from(e in Palee.Undo.Entry, where: e.action == "day_workout.set"),
      set: [status: "discarded"]
    )

    athlete = user_fixture(%{role: :athlete, nickname: "undo_athlete"})
    AnalyticsHelpers.add_membership(ctx.organization, athlete, :athlete)

    # Assigned as the programming flows do (the package check is theirs).
    {:ok, %{id: assignment_id}} =
      Palee.Workouts.assign_workout(ctx.context, %{
        master_workout_id: copy_id,
        athlete_ids: [athlete.id],
        scheduled_for: Date.utc_today()
      })

    %{"programme" => %{"id" => programme_id}} =
      ctx.other
      |> send_json(:post, "#{ctx.admin}/programmes", %{
        title: "Cindy weeks",
        draft_weeks: 1,
        draft_days: [%{day: 0, workout_id: copy_id}]
      })
      |> json_response(201)

    assert %{"done" => %{"action" => "workout.copy"}} = undo(ctx)
    refute in_library?(ctx, copy_id)
    assert admin_workout(ctx, copy_id)

    assert {:ok, %{master_workout_id: ^copy_id}} =
             Palee.Workouts.get_assignment(ctx.context, assignment_id)

    assert [%{"workout_id" => ^copy_id}] =
             get_json(ctx.owner, "#{ctx.admin}/programmes/#{programme_id}")["programme"][
               "draft_days"
             ]

    # The day's WOD (filed for the day from the copy) still stands on it.
    assert [%{"master_workout_id" => day_wod}] =
             get_json(
               ctx.owner,
               "#{ctx.admin}/schedule/day-workouts?from=#{day}&to=#{day}"
             )["day_workouts"]

    assert copy_id in [day_wod, admin_workout(ctx, day_wod)["source_workout_id"]]
  end

  test "a WOD moved, iconed or tagged by someone else since stays as they left it", ctx do
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})
    path = "#{ctx.admin}/workouts/#{workout.id}"

    %{"id" => folder_a} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: "A"})
      |> json_response(201)

    %{"id" => folder_b} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: "B"})
      |> json_response(201)

    ctx.owner
    |> send_json(:patch, "#{path}/library", %{folder_id: folder_a})
    |> json_response(200)

    ctx.other
    |> send_json(:patch, "#{path}/library", %{folder_id: folder_b})
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert admin_workout(ctx, workout.id)["folder_id"] == folder_b

    ctx.owner |> send_json(:patch, "#{path}/icon", %{icon: "🔥"}) |> json_response(200)
    ctx.other |> send_json(:patch, "#{path}/icon", %{icon: "💪"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert admin_workout(ctx, workout.id)["icon"] == "💪"

    ctx.owner
    |> send_json(:put, "#{path}/benchmark", %{benchmark_key: "annie"})
    |> json_response(200)

    ctx.other
    |> send_json(:put, "#{path}/benchmark", %{benchmark_key: "jackie"})
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert admin_workout(ctx, workout.id)["benchmark_key"] == "jackie"

    # The folder it would go back into is gone.
    ctx.owner |> send_json(:patch, "#{path}/library", %{folder_id: nil}) |> json_response(200)

    assert response(
             send_json(ctx.other, :delete, "#{ctx.admin}/workout-folders/#{folder_b}"),
             204
           )

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert admin_workout(ctx, workout.id)["folder_id"] == nil
  end

  test "a WOD's icon, benchmark and folder come back", ctx do
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})

    conn = send_json(ctx.owner, :patch, "#{ctx.admin}/workouts/#{workout.id}/icon", %{icon: "🔥"})
    assert json_response(conn, 200)
    assert %{"action" => "workout.update"} = offered(conn)

    undo(ctx)
    refute admin_workout(ctx, workout.id)["icon_source"] == "coach"
    redo(ctx)
    assert %{"icon" => "🔥", "icon_source" => "coach"} = admin_workout(ctx, workout.id)

    ctx.owner
    |> send_json(:put, "#{ctx.admin}/workouts/#{workout.id}/benchmark", %{benchmark_key: "annie"})
    |> json_response(200)

    undo(ctx)
    assert admin_workout(ctx, workout.id)["benchmark_key"] == nil
    redo(ctx)
    assert admin_workout(ctx, workout.id)["benchmark_key"] == "annie"

    %{"id" => folder_id} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: "Benchmarks"})
      |> json_response(201)

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workouts/#{workout.id}/library", %{folder_id: folder_id})
    |> json_response(200)

    undo(ctx)
    assert admin_workout(ctx, workout.id)["folder_id"] == nil
    redo(ctx)
    assert admin_workout(ctx, workout.id)["folder_id"] == folder_id
  end

  # ── Programmes ─────────────────────────────────────────────────────────

  defp published_programme(ctx) do
    first = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context, title: "Engine A"})

    programme =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/programmes", %{
        title: "Engine 2 weeks",
        price_cents: 4_000,
        draft_weeks: 2,
        draft_days: [%{day: 0, workout_id: first.id}]
      })
      |> json_response(201)
      |> Map.fetch!("programme")

    ctx.owner
    |> send_json(:post, "#{ctx.admin}/programmes/#{programme["id"]}/publish", %{changelog: "1"})
    |> json_response(200)
    |> Map.fetch!("programme")
  end

  defp programme(ctx, id),
    do: get_json(ctx.owner, "#{ctx.admin}/programmes/#{id}")["programme"]

  test "a programme archived, restored and edited comes back", ctx do
    %{"id" => id} = published_programme(ctx)

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/programmes/#{id}/archive")
    assert json_response(conn, 200)
    assert %{"action" => "programme.archive", "label" => "Engine 2 weeks"} = offered(conn)

    undo(ctx)
    assert programme(ctx, id)["status"] == "published"
    redo(ctx)
    assert programme(ctx, id)["status"] == "archived"

    ctx.owner |> send_json(:post, "#{ctx.admin}/programmes/#{id}/restore") |> json_response(200)
    undo(ctx)
    assert programme(ctx, id)["status"] == "archived"
    redo(ctx)
    assert programme(ctx, id)["status"] == "published"

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/programmes/#{id}", %{title: "Engine", price_cents: 5_000})
    |> json_response(200)

    undo(ctx)
    assert %{"title" => "Engine 2 weeks", "price_cents" => 4_000} = programme(ctx, id)
    redo(ctx)
    assert %{"title" => "Engine", "price_cents" => 5_000} = programme(ctx, id)

    # Someone else restores what the owner archived: the undo is refused.
    ctx.owner |> send_json(:post, "#{ctx.admin}/programmes/#{id}/archive") |> json_response(200)
    ctx.other |> send_json(:post, "#{ctx.admin}/programmes/#{id}/restore") |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a hidden review shows again", ctx do
    programme = published_programme(ctx)

    ctx.owner
    |> send_json(:put, "#{ctx.admin}/payments/account", %{
      provider: "sandbox",
      environment: "test"
    })
    |> json_response(200)

    buyer = ctx.as.(ctx.member)

    result =
      buyer
      |> send_json(:post, "#{ctx.me}/programmes/#{programme["id"]}/buy", %{
        idempotency_key: "undo-buy",
        start_now: true,
        language: "el"
      })
      |> json_response(200)

    ref = URI.decode_query(URI.parse(result["payment"]["redirect_url"]).query)["sandbox_checkout"]

    buyer
    |> send_json(:post, "#{ctx.me}/payments/sandbox/complete", %{
      provider_ref: ref,
      outcome: "succeeded"
    })
    |> json_response(200)

    %{"review" => %{"id" => review_id}} =
      buyer
      |> send_json(:post, "#{ctx.me}/programme-purchases/#{result["purchase_id"]}/review", %{
        rating: 2,
        body: "Off topic"
      })
      |> json_response(200)

    conn =
      send_json(ctx.owner, :post, "#{ctx.admin}/programme-reviews/#{review_id}/moderate", %{
        hidden_reason: "off_topic"
      })

    assert json_response(conn, 200)
    assert %{"action" => "programme.review_moderate"} = offered(conn)

    review = fn ->
      get_json(ctx.owner, "#{ctx.admin}/programmes/#{programme["id"]}/reviews")["reviews"]
      |> Enum.find(&(&1["id"] == review_id))
    end

    undo(ctx)
    assert review.()["status"] == "published"
    redo(ctx)
    assert %{"status" => "hidden", "hidden_reason" => "off_topic"} = review.()

    # Shown again by someone else since: the undo is refused and names them.
    ctx.other
    |> send_json(:post, "#{ctx.admin}/programme-reviews/#{review_id}/moderate", %{})
    |> json_response(200)

    assert %{"code" => "undo_conflict", "details" => %{"by_user_id" => by}} = undo(ctx, 409)
    assert by == ctx.other_user.id
    assert review.()["status"] == "published"
  end

  # ── Rank ladders and challenges ────────────────────────────────────────

  defp ladder_ids(ctx),
    do: get_json(ctx.owner, "#{ctx.admin}/rank-ladders")["ladders"] |> Enum.map(& &1["id"])

  test "a rank ladder made or archived comes back", ctx do
    conn = send_json(ctx.owner, :post, "#{ctx.admin}/rank-ladders", %{template: "bjj_adult"})
    %{"ladder" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "rank_ladder.create"} = offered(conn)

    undo(ctx)
    refute id in ladder_ids(ctx)
    redo(ctx)
    assert id in ladder_ids(ctx)

    conn = send_json(ctx.owner, :delete, "#{ctx.admin}/rank-ladders/#{id}")
    assert response(conn, 204)
    assert %{"action" => "rank_ladder.delete"} = offered(conn)

    undo(ctx)
    assert id in ladder_ids(ctx)
    redo(ctx)
    refute id in ladder_ids(ctx)
  end

  test "a challenge edited comes back, unless someone edited it since", ctx do
    today = Date.utc_today()

    body = %{
      title: "Streak Week",
      description: "Hit two sessions",
      criteria_type: "workout_count",
      criteria_value: %{count: 2},
      badge_key: "challenge_streak_week",
      badge_label: "Streak Week",
      starts_at: Date.to_iso8601(today),
      ends_at: Date.to_iso8601(Date.add(today, 7))
    }

    %{"challenge" => %{"id" => id}} =
      ctx.owner |> send_json(:post, "#{ctx.admin}/challenges", body) |> json_response(201)

    path = "#{ctx.admin}/challenges/#{id}"
    title = fn -> get_json(ctx.owner, path)["challenge"]["title"] end
    edit = fn conn, changes -> send_json(conn, :patch, path, Map.merge(body, changes)) end

    conn =
      edit.(ctx.owner, %{title: "Streak Month", ends_at: Date.to_iso8601(Date.add(today, 30))})

    assert json_response(conn, 200)
    assert %{"action" => "challenge.update", "label" => "Streak Month"} = offered(conn)

    undo(ctx)
    assert title.() == "Streak Week"
    redo(ctx)
    assert title.() == "Streak Month"

    edit.(ctx.owner, %{title: "Streak A"}) |> json_response(200)
    edit.(ctx.other, %{title: "Streak B"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert title.() == "Streak B"
  end

  # ── Injuries, metrics, coaching ────────────────────────────────────────

  test "an injury healed or reopened comes back", ctx do
    %{"injury" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/wellbeing/users/#{ctx.member.id}/injuries", %{
        body_area: "knee",
        severity: "mild",
        visibility: "admin_only"
      })
      |> json_response(201)

    status = fn ->
      get_json(ctx.owner, "#{ctx.admin}/wellbeing/injuries")["injuries"]
      |> Enum.find(&(&1["id"] == id))
      |> Map.fetch!("status")
    end

    conn = send_json(ctx.owner, :patch, "#{ctx.admin}/wellbeing/injuries/#{id}/heal", %{})
    assert json_response(conn, 200)
    assert %{"action" => "injury.heal"} = offered(conn)

    undo(ctx)
    assert status.() == "active"
    redo(ctx)
    assert status.() == "healed"

    ctx.owner
    |> send_json(:post, "#{ctx.admin}/wellbeing/injuries/#{id}/reopen")
    |> json_response(200)

    undo(ctx)
    assert status.() == "healed"
    redo(ctx)
    assert status.() == "active"

    # Healed again by someone else: the reopen's undo would heal it twice.
    ctx.other |> send_json(:patch, "#{ctx.admin}/wellbeing/injuries/#{id}/heal", %{})
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a metric reset is undone through its own undo and done again", ctx do
    path = "#{ctx.admin}/analytics/metrics/training.no_show_rate/reset"
    conn = send_json(ctx.owner, :post, path)
    %{"reset" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "metric.reset"} = offered(conn)

    undo(ctx)

    resets = fn -> get_json(ctx.owner, "#{ctx.admin}/analytics/resets")["entries"] end
    assert %{"undone_at" => undone} = Enum.find(resets.(), &(&1["id"] == id))
    assert undone

    redo(ctx)
    assert Enum.count(resets.(), &is_nil(&1["undone_at"])) == 1

    # Undone by hand since: a conflict.
    [%{"id" => again}] = Enum.filter(resets.(), &is_nil(&1["undone_at"]))
    ctx.owner |> send_json(:post, "#{ctx.admin}/analytics/resets/#{again}/undo")
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a coaching relationship started is ended and started again", ctx do
    coach = user_fixture(%{nickname: "undo_coach"})
    AnalyticsHelpers.add_membership(ctx.organization, coach, :coach)

    conn =
      send_json(ctx.owner, :post, "#{ctx.staff}/coaching-relationships", %{
        coach_user_id: coach.id,
        client_user_id: ctx.member.id
      })

    %{"relationship" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "coaching_relationship.create"} = offered(conn)

    active = fn ->
      get_json(ctx.owner, "#{ctx.staff}/coaching-relationships")["relationships"]
      |> Enum.filter(&(&1["client_user_id"] == ctx.member.id and is_nil(&1["ended_at"])))
    end

    undo(ctx)
    assert active.() == []
    redo(ctx)
    assert [%{"id" => new_id}] = active.()
    refute new_id == id
  end

  # ── More conflicts and refusals ────────────────────────────────────────

  defp set_role(ctx, user, role) do
    Repo.update_all(
      from(m in OrganizationMembership,
        where: m.user_id == ^user.id and m.organization_id == ^ctx.organization.id
      ),
      set: [role: role, roles: [role]]
    )
  end

  test "a deleted folder comes back with its subfolders; a WOD moved away meanwhile stays", ctx do
    folder = fn name, parent ->
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: name, parent_id: parent})
      |> json_response(201)
      |> Map.fetch!("id")
    end

    parent = folder.("Parent", nil)
    _child = folder.("Child", parent)
    elsewhere = folder.("Elsewhere", nil)
    stays = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})
    moves = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})

    for workout <- [stays, moves] do
      ctx.owner
      |> send_json(:patch, "#{ctx.admin}/workouts/#{workout.id}/library", %{folder_id: parent})
      |> json_response(200)
    end

    assert response(send_json(ctx.owner, :delete, "#{ctx.admin}/workout-folders/#{parent}"), 204)
    assert folder_named(ctx, "Child")["parent_id"] == nil

    # Someone else files one of its WODs somewhere else meanwhile.
    ctx.other
    |> send_json(:patch, "#{ctx.admin}/workouts/#{moves.id}/library", %{folder_id: elsewhere})
    |> json_response(200)

    undo(ctx)
    assert %{"id" => back} = folder_named(ctx, "Parent")
    assert folder_named(ctx, "Child")["parent_id"] == back
    assert admin_workout(ctx, stays.id)["folder_id"] == back
    assert admin_workout(ctx, moves.id)["folder_id"] == elsewhere
  end

  test "a box type renamed by someone else since keeps their name", ctx do
    %{"workout_kind" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-kinds", %{label: "Ruck", family: "functional"})
      |> json_response(201)

    ctx.owner |> send_json(:patch, "#{ctx.admin}/workout-kinds/#{id}", %{label: "Ruck A"})
    ctx.other |> send_json(:patch, "#{ctx.admin}/workout-kinds/#{id}", %{label: "Ruck B"})
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a programme archived and published again as a new version is not restored", ctx do
    %{"id" => id} = published_programme(ctx)

    ctx.owner |> send_json(:post, "#{ctx.admin}/programmes/#{id}/archive") |> json_response(200)
    ctx.other |> send_json(:post, "#{ctx.admin}/programmes/#{id}/restore") |> json_response(200)

    ctx.other
    |> send_json(:post, "#{ctx.admin}/programmes/#{id}/publish", %{changelog: "2"})
    |> json_response(200)

    ctx.other |> send_json(:post, "#{ctx.admin}/programmes/#{id}/archive") |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert programme(ctx, id)["status"] == "archived"
  end

  test "an undo is refused once the right it needed is gone", ctx do
    %{"id" => id} = published_programme(ctx)

    ctx.other |> send_json(:post, "#{ctx.admin}/programmes/#{id}/archive") |> json_response(200)
    set_role(ctx, ctx.other_user, :coach)

    assert %{"code" => "undo_refused"} =
             ctx.other |> send_json(:post, "#{ctx.staff}/undo") |> json_response(409)

    assert programme(ctx, id)["status"] == "archived"
  end

  test "a new ladder edited by someone else since is not archived", ctx do
    %{"ladder" => %{"id" => id} = ladder} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/rank-ladders", %{template: "bjj_adult"})
      |> json_response(201)

    ctx.other
    |> send_json(:put, "#{ctx.admin}/rank-ladders/#{id}", %{
      name: "Renamed",
      discipline: ladder["discipline"],
      style: ladder["style"],
      ranks: ladder["ranks"]
    })
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert id in ladder_ids(ctx)

    # Archived by someone else meanwhile: a conflict too.
    %{"ladder" => %{"id" => second}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/rank-ladders", %{template: "bjj_adult"})
      |> json_response(201)

    assert response(send_json(ctx.other, :delete, "#{ctx.admin}/rank-ladders/#{second}"), 204)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a coaching relationship ended or no longer possible is not touched", ctx do
    coach = user_fixture(%{nickname: "undo_coach2"})
    AnalyticsHelpers.add_membership(ctx.organization, coach, :coach)
    path = "#{ctx.staff}/coaching-relationships"

    %{"relationship" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, path, %{coach_user_id: coach.id, client_user_id: ctx.member.id})
      |> json_response(201)

    ctx.other |> send_json(:post, "#{path}/#{id}/end") |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)

    # Undone, then the coach is no longer a coach: doing it again is a conflict.
    ctx.owner
    |> send_json(:post, path, %{coach_user_id: coach.id, client_user_id: ctx.member.id})
    |> json_response(201)

    undo(ctx)
    set_role(ctx, coach, :member)
    assert %{"code" => "undo_conflict"} = redo(ctx, 409)
  end

  # ── Re-review notes ────────────────────────────────────────────────────

  test "a WOD made in a new folder, undone, lets the folder be undone too", ctx do
    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workout-folders", %{name: "Fresh"})
    %{"id" => folder_id} = json_response(conn, 201)

    %{"draft" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workouts", %{folder_id: folder_id})
      |> json_response(201)

    assert admin_workout(ctx, id)["folder_id"] == folder_id

    assert %{"done" => %{"action" => "workout.create"}} = undo(ctx)
    assert admin_workout(ctx, id)["folder_id"] == nil
    assert %{"done" => %{"action" => "workout_folder.create"}} = undo(ctx)
    refute folder_named(ctx, "Fresh")

    # Done again: the folder comes back as a new one, so the WOD's folder is
    # gone and putting it back in the library is a conflict.
    assert %{"done" => %{"action" => "workout_folder.create"}} = redo(ctx)
    assert folder_named(ctx, "Fresh")
    assert %{"code" => "undo_conflict"} = redo(ctx, 409)
    refute in_library?(ctx, id)
  end

  test "a WOD taken out of the library goes back into its folder", ctx do
    folder_id =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: "Keep"})
      |> json_response(201)
      |> Map.fetch!("id")

    %{"draft" => %{"id" => id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workouts", %{folder_id: folder_id})
      |> json_response(201)

    undo(ctx)
    assert admin_workout(ctx, id)["folder_id"] == nil
    redo(ctx)
    assert in_library?(ctx, id)
    assert admin_workout(ctx, id)["folder_id"] == folder_id
  end

  test "a folder deleted again is refused once what it holds changed", ctx do
    parent =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workout-folders", %{name: "Holder"})
      |> json_response(201)
      |> Map.fetch!("id")

    wod = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workouts/#{wod.id}/library", %{folder_id: parent})
    |> json_response(200)

    assert response(send_json(ctx.owner, :delete, "#{ctx.admin}/workout-folders/#{parent}"), 204)
    undo(ctx)
    %{"id" => back} = folder_named(ctx, "Holder")
    assert admin_workout(ctx, wod.id)["folder_id"] == back

    # Someone else files another WOD in it meanwhile.
    added = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context})

    ctx.other
    |> send_json(:patch, "#{ctx.admin}/workouts/#{added.id}/library", %{folder_id: back})
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = redo(ctx, 409)
    assert folder_named(ctx, "Holder")
  end

  test "a copy that a class and a series use keeps working once out of the library", ctx do
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context, title: "Grace"})

    %{"workout" => %{"id" => copy_id}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/workouts/#{workout.id}/copy", %{})
      |> json_response(201)

    slot = slot_fixture(%{id: copy_id}, %{tenant_context: ctx.context})
    class_type = class_type_fixture(%{name: "Undo Series", tenant_context: ctx.context})
    first = Date.add(Date.utc_today(), 1)

    %{"series" => %{"id" => series_id, "master_workout_id" => series_wod}} =
      ctx.other
      |> send_json(:post, "#{ctx.admin}/schedule/slots/series", %{
        class_type_id: class_type.id,
        master_workout_id: copy_id,
        name: "Undo weekly",
        duration_minutes: 60,
        timezone: "Etc/UTC",
        starts_on: Date.to_iso8601(first),
        ends_on: Date.to_iso8601(Date.add(first, 7)),
        local_start_time: "09:00:00",
        weekdays: [Date.day_of_week(first)],
        excluded_dates: [],
        capacity: 14,
        auto_approve: false,
        booking_timeout_minutes: 30
      })
      |> json_response(201)

    assert %{"done" => %{"action" => "workout.copy"}} = undo(ctx)
    refute in_library?(ctx, copy_id)

    still = unwrap(Palee.Scheduling.SchedulingStore.get_slot(ctx.context, slot.id))
    assert still.master_workout_id == slot.master_workout_id
    assert admin_workout(ctx, still.master_workout_id)

    assert %{master_workout_id: ^series_wod} =
             unwrap(Palee.Scheduling.get_class_series(ctx.context, series_id))

    assert admin_workout(ctx, series_wod)
    assert copy_id in [series_wod, admin_workout(ctx, series_wod)["source_workout_id"]]
  end

  defp unwrap({:ok, value}), do: value
  defp unwrap(value), do: value

  test "a new ladder whose rank was awarded since is not archived", ctx do
    %{"ladder" => %{"id" => id, "ranks" => [white | _]}} =
      ctx.owner
      |> send_json(:post, "#{ctx.admin}/rank-ladders", %{template: "bjj_adult"})
      |> json_response(201)

    ctx.other
    |> send_json(:post, "#{ctx.staff}/clients/#{ctx.member.id}/ranks", %{
      ladder_id: id,
      rank_id: white["id"]
    })
    |> json_response(201)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert id in ladder_ids(ctx)
  end

  test "a coach's self-assignment undone sends the managers one correction", ctx do
    coach = user_fixture(%{nickname: "undo_self_coach"})
    AnalyticsHelpers.add_membership(ctx.organization, coach, :coach)
    athlete = user_fixture(%{role: :athlete, nickname: "undo_self_athlete"})
    AnalyticsHelpers.add_membership(ctx.organization, athlete, :athlete)
    coach_conn = ctx.as.(coach)

    told = fn user ->
      user.id
      |> Palee.Notifications.list_for_user()
      |> Enum.filter(&(&1.type == "coach_client_assigned"))
    end

    conn =
      send_json(coach_conn, :post, "#{ctx.staff}/coaching-relationships", %{
        client_user_id: athlete.id
      })

    assert %{"relationship" => %{"origin" => "self_assigned"}} = json_response(conn, 201)
    assert %{"action" => "coaching_relationship.create"} = offered(conn)
    assert [_told] = told.(ctx.owner_user)

    assert %{"done" => _} =
             coach_conn |> send_json(:post, "#{ctx.staff}/undo") |> json_response(200)

    for manager <- [ctx.owner_user, ctx.other_user] do
      assert [%{payload: %{"undone" => true}}] =
               Enum.filter(told.(manager), &(&1.payload["undone"] == true))
    end

    assert told.(coach) == []

    # Done again after the correction: they hear of it again, once.
    coach_conn |> send_json(:post, "#{ctx.staff}/redo") |> json_response(200)
    assert length(told.(ctx.owner_user)) == 3
  end
end
