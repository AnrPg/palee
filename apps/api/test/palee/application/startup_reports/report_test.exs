defmodule Palee.Application.StartupReports.ReportTest do
  use ExUnit.Case, async: true

  alias Palee.Application.StartupReports.Report

  test "keeps what it can type, bounds text and drops the rest" do
    assert {:ok, report} =
             Report.new(%{
               "cause" => "browser-old",
               "code" => "K7Q2XD",
               "path" => "/box/today?token=secret#x",
               "user_agent" => String.duplicate("a", 600),
               "os" => "ios",
               "os_version" => "11.4",
               "browser" => "safari",
               "browser_version" => 11,
               "online" => true,
               "error_kind" => "syntax",
               "error_message" => "SyntaxError:\nUnexpected token '?'",
               "error_source" => "https://palee.app/_next/static/chunks/a.js?v=1",
               "error_count" => 3,
               "locale" => "el",
               "missing" => ["Proxy", "evil", "Proxy"]
             })

    assert report.cause == "browser-old"
    assert report.path == "/box/today"
    assert String.length(report.user_agent) == 400
    assert report.error_message == "SyntaxError: Unexpected token '?'"
    assert report.error_source == "https://palee.app/_next/static/chunks/a.js"
    assert report.missing == ["Proxy"]
  end

  test "drops values it does not know" do
    assert {:ok, report} =
             Report.new(%{
               "cause" => "bug",
               "code" => "<script>",
               "os" => "beos",
               "browser" => "netscape",
               "browser_version" => -1,
               "online" => "yes",
               "locale" => "../../etc",
               "missing" => "Proxy"
             })

    assert %Report{
             code: nil,
             os: nil,
             browser: nil,
             browser_version: nil,
             online: nil,
             locale: nil
           } =
             report

    assert report.missing == []
  end

  test "needs a cause it knows" do
    assert {:error, :invalid_cause} = Report.new(%{"cause" => "aliens"})
    assert {:error, :invalid_cause} = Report.new(%{})
    assert {:error, :invalid_cause} = Report.new("nope")
  end
end
