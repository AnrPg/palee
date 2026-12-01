defmodule PaleeWeb.StartupReportControllerTest do
  use PaleeWeb.ConnCase, async: true

  import ExUnit.CaptureLog

  setup do
    handler = "startup-report-test-#{System.unique_integer([:positive])}"
    test_pid = self()

    :telemetry.attach(
      handler,
      [:palee, :web, :startup_failure],
      fn _event, measurements, metadata, _config ->
        send(test_pid, {:startup_failure, measurements, metadata})
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler) end)
  end

  test "records a failed start as a metric and a log line, without sign-in", %{conn: conn} do
    log =
      capture_log(fn ->
        conn =
          conn
          |> put_req_header("content-type", "application/json")
          |> post("/api/startup-reports", %{
            cause: "browser-old",
            code: "K7Q2XD",
            os: "ios",
            os_version: "11.4",
            browser: "safari",
            error_kind: "syntax",
            error_message: "SyntaxError: Unexpected token '?'"
          })

        assert response(conn, 204) == ""
      end)

    assert_receive {:startup_failure, %{count: 1},
                    %{cause: "browser-old", browser: "safari", os: "ios"}}

    assert log =~ "web_startup_failure"
    assert log =~ "K7Q2XD"
  end

  test "answers the same to a report it cannot read, and records nothing", %{conn: conn} do
    conn = post(conn, "/api/startup-reports", %{cause: "aliens"})

    assert response(conn, 204) == ""
    refute_receive {:startup_failure, _, _}
  end
end
