defmodule PaleeWeb.JournalNudgeControllerTest do
  @moduledoc """
  ADR-1000 over HTTP: the Feed card and its ✕, «Υπενθυμίσεις Journal», the
  summary, the Feed's tiers and weekly theme, and the Palee team's themes.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.Organizations

  setup %{conn: conn} do
    member = user_fixture()
    %{conn: conn, member: member}
  end

  defp authed(ctx), do: ctx.conn |> recycle() |> put_bearer_token(ctx.member)

  test "card, ✕, reminders and summary", ctx do
    assert %{"card" => %{"kind" => "hello"}} =
             authed(ctx) |> get("/api/me/journal/prompt") |> json_response(200)

    assert authed(ctx) |> post("/api/me/journal/prompt/dismiss") |> response(204)
    assert %{"card" => nil} = authed(ctx) |> get("/api/me/journal/prompt") |> json_response(200)

    assert %{"frequency" => "few"} =
             authed(ctx) |> get("/api/me/journal/reminders") |> json_response(200)

    assert %{"frequency" => "often"} =
             authed(ctx)
             |> put("/api/me/journal/reminders", %{frequency: "often"})
             |> json_response(200)

    assert authed(ctx)
           |> put("/api/me/journal/reminders", %{frequency: "daily"})
           |> json_response(422)

    assert %{
             "streak" => %{"weeks" => 0, "goal" => 3},
             "week" => %{"entries" => 0},
             "memories" => []
           } =
             authed(ctx) |> get("/api/me/journal/summary") |> json_response(200)
  end

  test "a mood note keeps its one-tap feel", ctx do
    assert %{"note" => %{"feel" => 2, "topic" => "mood"}} =
             authed(ctx)
             |> post("/api/me/journal/notes", %{topic: "mood", body: "Καλά", feel: 2})
             |> json_response(201)
  end

  test "the Palee team writes a week's theme; members read it in their language", ctx do
    vendor = user_fixture()
    {:ok, _vendor} = Organizations.grant_vendor(vendor.id)
    platform = ctx.conn |> recycle() |> put_bearer_token(vendor)

    today = Date.utc_today()
    monday = Date.add(today, 1 - Date.day_of_week(today))

    assert %{"title" => %{"el" => "Δοκιμή"}} =
             platform
             |> put("/api/platform/weekly-themes", %{
               starts_on: Date.to_iso8601(monday),
               title: %{el: "Δοκιμή", en: "Test"},
               prompt: %{el: "Γράψε", en: "Write"}
             })
             |> json_response(200)

    assert platform
           |> recycle()
           |> put("/api/platform/weekly-themes", %{
             starts_on: Date.to_iso8601(Date.add(monday, 1)),
             title: %{en: "x"},
             prompt: %{en: "y"}
           })
           |> json_response(422)

    assert authed(ctx) |> get("/api/platform/weekly-themes") |> json_response(403)

    assert %{
             "themes" => [%{"title" => %{"el" => _, "en" => _}} | _],
             "athlete_stories" => [_ | _]
           } =
             platform
             |> recycle()
             |> get("/api/platform/weekly-themes/templates")
             |> json_response(200)

    assert %{"theme" => %{"title" => title}} =
             authed(ctx) |> get("/api/me/feed/theme") |> json_response(200)

    assert title in ["Test", "Δοκιμή"]

    assert %{"posts" => _posts} =
             authed(ctx) |> get("/api/me/feed?tier=palee") |> json_response(200)
  end
end
