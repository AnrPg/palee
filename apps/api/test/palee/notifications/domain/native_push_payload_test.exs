defmodule Palee.Notifications.Domain.NativePushPayloadTest do
  use ExUnit.Case, async: true

  alias Palee.Notifications.Domain.NativePushPayload

  @message %{
    title: "Η κράτηση εγκρίθηκε",
    body: "CrossFit, Τρίτη 18:00",
    url: "/org/box/box/schedule",
    notification_id: "n-1"
  }

  test "the FCM message carries the text and the link as data" do
    assert %{
             "message" => %{
               "token" => "tok",
               "notification" => %{"title" => "Η κράτηση εγκρίθηκε"},
               "data" => %{"url" => "/org/box/box/schedule", "notification_id" => "n-1"},
               "android" => %{"priority" => "high"}
             }
           } = NativePushPayload.fcm("tok", @message)
  end

  test "the APNs payload has an alert and the link beside aps" do
    payload = NativePushPayload.apns(@message)

    assert payload["aps"]["alert"] == %{
             "title" => "Η κράτηση εγκρίθηκε",
             "body" => "CrossFit, Τρίτη 18:00"
           }

    assert payload["url"] == "/org/box/box/schedule"
  end

  test "missing fields are left out and long text is cut" do
    payload = NativePushPayload.apns(%{body: String.duplicate("α", 2_000)})
    refute Map.has_key?(payload, "url")
    assert payload["aps"]["alert"]["title"] == "Palee"
    assert String.length(payload["aps"]["alert"]["body"]) == 600
  end

  test "ADR-600: a stack's tag replaces the earlier push on the phone" do
    message = Map.put(@message, :tag, "palee-0123456789abcdef")

    assert NativePushPayload.fcm("tok", message)["message"]["android"]["notification"]["tag"] ==
             "palee-0123456789abcdef"

    assert NativePushPayload.apns(message)["aps"]["thread-id"] == "palee-0123456789abcdef"

    assert {"apns-collapse-id", "palee-0123456789abcdef"} in NativePushPayload.apns_headers(
             "app.palee.member",
             "jwt",
             message
           )

    refute Map.has_key?(
             NativePushPayload.fcm("tok", @message)["message"]["android"]["notification"],
             "tag"
           )

    refute Enum.any?(
             NativePushPayload.apns_headers("t", "jwt", @message),
             &(elem(&1, 0) == "apns-collapse-id")
           )
  end

  test "APNs headers name the topic and the provider token" do
    headers = NativePushPayload.apns_headers("app.palee.member", "jwt")
    assert {"apns-topic", "app.palee.member"} in headers
    assert {"authorization", "bearer jwt"} in headers
    assert {"apns-push-type", "alert"} in headers
  end

  test "FCM answers are read into delivered, gone or an error" do
    assert NativePushPayload.fcm_result(200, %{}) == :ok
    assert NativePushPayload.fcm_result(404, %{}) == {:error, :expired}

    unregistered = %{"error" => %{"details" => [%{"errorCode" => "UNREGISTERED"}]}}
    assert NativePushPayload.fcm_result(400, unregistered) == {:error, :expired}

    bad_token = %{
      "error" => %{"details" => [%{"fieldViolations" => [%{"field" => "message.token"}]}]}
    }

    assert NativePushPayload.fcm_result(400, bad_token) == {:error, :expired}
    assert {:error, {:http_error, 400, _}} = NativePushPayload.fcm_result(400, %{"error" => %{}})
    assert {:error, {:http_error, 503, _}} = NativePushPayload.fcm_result(503, "down")
  end

  test "APNs answers are read into delivered, gone or an error" do
    assert NativePushPayload.apns_result(200, "") == :ok
    assert NativePushPayload.apns_result(410, %{"reason" => "Unregistered"}) == {:error, :expired}

    assert NativePushPayload.apns_result(400, %{"reason" => "BadDeviceToken"}) ==
             {:error, :expired}

    assert {:error, {:http_error, 429, _}} =
             NativePushPayload.apns_result(429, %{"reason" => "TooManyRequests"})
  end

  describe "ADR-850: buttons" do
    @buttons Map.merge(@message, %{
               actions: [
                 %{"action" => "check_in", "title" => "Check-in"},
                 %{"action" => "late", "title" => "Αργώ λίγο"}
               ],
               action_token: "tok-1"
             })

    test "Android gets data only, for the app to show with its buttons" do
      %{"message" => message} = NativePushPayload.fcm("tok", @buttons)
      refute Map.has_key?(message, "notification")
      refute Map.has_key?(message["android"], "notification")

      assert %{
               "palee_title" => "Η κράτηση εγκρίθηκε",
               "palee_body" => "CrossFit, Τρίτη 18:00",
               "palee_action_token" => "tok-1",
               "url" => "/org/box/box/schedule",
               "notification_id" => "n-1"
             } = message["data"]

      assert [%{"action" => "check_in"}, %{"action" => "late", "title" => "Αργώ λίγο"}] =
               Jason.decode!(message["data"]["palee_actions"])

      assert Enum.all?(message["data"], fn {_key, value} -> is_binary(value) end)
    end

    test "iOS names the buttons' category and carries the token" do
      payload = NativePushPayload.apns(@buttons)
      assert payload["aps"]["category"] == "palee.check_in+late"
      assert payload["palee_action_token"] == "tok-1"
      assert payload["aps"]["alert"]["title"] == "Η κράτηση εγκρίθηκε"
    end

    test "without a token there are no buttons" do
      message = Map.delete(@buttons, :action_token)
      assert NativePushPayload.fcm("tok", message)["message"]["notification"]
      refute NativePushPayload.apns(message)["aps"]["category"]
    end
  end

  test "buttons go only to app builds that show them (3.1.0 on)" do
    assert NativePushPayload.buttons_supported?("3.1.0")
    assert NativePushPayload.buttons_supported?("3.10")
    assert NativePushPayload.buttons_supported?("4.0.0")
    refute NativePushPayload.buttons_supported?("3.0.0")
    refute NativePushPayload.buttons_supported?("2.9.9")
    refute NativePushPayload.buttons_supported?(nil)
    refute NativePushPayload.buttons_supported?("dev")
  end
end
