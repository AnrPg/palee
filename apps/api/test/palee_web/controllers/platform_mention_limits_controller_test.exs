defmodule PaleeWeb.PlatformMentionLimitsControllerTest do
  @moduledoc "ADR-1040 §2.6: the Palee team changes the @mention limits from /platform."

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.Organizations

  test "the Palee team reads and changes the limits; nobody else can", %{conn: conn} do
    vendor = user_fixture()
    {:ok, _vendor} = Organizations.grant_vendor(vendor.id)
    platform = fn -> conn |> recycle() |> put_bearer_token(vendor) end

    assert %{"max_per_text" => 10, "all_daily_limit" => 3, "hourly_notifications" => 30} =
             platform.() |> get("/api/platform/mention-limits") |> json_response(200)

    assert %{"max_per_text" => 5, "all_daily_limit" => 3} =
             platform.()
             |> put("/api/platform/mention-limits", %{max_per_text: 5})
             |> json_response(200)

    assert platform.()
           |> put("/api/platform/mention-limits", %{max_per_text: 0})
           |> json_response(422)

    assert Palee.Mentions.limits().max_per_text == 5

    member = user_fixture()

    assert conn
           |> recycle()
           |> put_bearer_token(member)
           |> get("/api/platform/mention-limits")
           |> json_response(403)
  end
end
