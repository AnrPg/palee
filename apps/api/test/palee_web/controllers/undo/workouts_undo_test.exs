defmodule PaleeWeb.Undo.WorkoutsUndoTest do
  @moduledoc """
  ADR-860, workouts and training: each reversible action done through the
  API, «Αναίρεση» puts it back, «Επανάληψη» does it again, and a change by
  someone else in between refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{AnalyticsHelpers, Organizations}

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

  test "a new draft is taken back and made again; an edited one stays", ctx do
    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workouts", %{})
    %{"draft" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "workout.create"} = offered(conn)

    undo(ctx)
    assert admin_workout(ctx, id) == nil
    assert %{"done" => %{"action" => "workout.create"}} = redo(ctx)

    %{"draft" => %{"id" => second}} =
      ctx.owner |> send_json(:post, "#{ctx.admin}/workouts", %{}) |> json_response(201)

    ctx.owner
    |> send_json(:patch, "#{ctx.admin}/workouts/#{second}/draft", %{
      title: "Edited",
      expected_source_revision: 0
    })
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert admin_workout(ctx, second)
  end

  test "a duplicate and a copy are taken back and made again", ctx do
    workout = workout_fixture(ctx.owner_user, %{tenant_context: ctx.context, title: "Murphish"})

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workouts/#{workout.id}/duplicate")
    %{"draft" => %{"id" => copy_id}} = json_response(conn, 201)
    assert %{"action" => "workout.duplicate"} = offered(conn)

    undo(ctx)
    assert admin_workout(ctx, copy_id) == nil
    redo(ctx)

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/workouts/#{workout.id}/copy", %{})
    %{"workout" => %{"id" => filed_id}} = json_response(conn, 201)
    assert %{"action" => "workout.copy"} = offered(conn)

    undo(ctx)
    assert admin_workout(ctx, filed_id) == nil
    redo(ctx)
    assert admin_workout(ctx, workout.id)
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
end
