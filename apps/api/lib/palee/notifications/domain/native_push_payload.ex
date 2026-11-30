defmodule Palee.Notifications.Domain.NativePushPayload do
  @moduledoc """
  Pure builders and result readers for native push (ADR-171).

  The message is the one web push sends (title, body, url, notification id);
  tapping the notification in the app opens `url` in the web view, exactly as
  the service worker does on the web. Text is cut so the payload stays far
  below the providers' 4 KB limit.

  ADR-600: a message with a `tag` (one stack of similar notifications)
  replaces the earlier one of the same tag on the phone: Android's
  notification `tag`, APNs' `apns-collapse-id` and `thread-id`.
  """

  @title_limit 120
  @body_limit 600

  @doc """
  The FCM HTTP v1 `messages:send` body for one Android token.

  ADR-850: a message with buttons goes as data only, so the app's own
  messaging service (`PaleeMessagingService`) shows it with its buttons even
  when the app is closed; Android would show a `notification` message itself,
  without them.
  """
  def fcm(token, message) when is_binary(token) and is_map(message) do
    case buttons(message) do
      nil -> fcm_notification(token, message)
      {actions, action_token} -> fcm_buttons(token, message, actions, action_token)
    end
  end

  defp fcm_buttons(token, message, actions, action_token) do
    %{
      "message" => %{
        "token" => token,
        "data" =>
          message
          |> data()
          |> Map.merge(%{
            "palee_title" => title(message),
            "palee_body" => body(message),
            "palee_actions" => Jason.encode!(actions),
            "palee_action_token" => action_token
          })
          |> put_tag("palee_tag", message),
        "android" => %{"priority" => "high"}
      }
    }
  end

  defp fcm_notification(token, message) do
    %{
      "message" => %{
        "token" => token,
        "notification" => %{"title" => title(message), "body" => body(message)},
        "data" => data(message),
        "android" => %{
          "priority" => "high",
          "notification" => put_tag(%{"channel_id" => "default"}, "tag", message)
        }
      }
    }
  end

  @doc """
  The APNs JSON payload.

  ADR-850: a message with buttons names its category (`palee.` + the
  buttons' actions, e.g. `palee.check_in+late`), which the app registers with
  the buttons' words in the person's language, and carries the token the
  buttons answer with.
  """
  def apns(message) when is_map(message) do
    aps =
      put_tag(
        %{
          "alert" => %{"title" => title(message), "body" => body(message)},
          "sound" => "default"
        },
        "thread-id",
        message
      )

    case buttons(message) do
      nil ->
        Map.merge(%{"aps" => aps}, data(message))

      {actions, action_token} ->
        Map.merge(
          %{"aps" => Map.put(aps, "category", category(actions))},
          Map.put(data(message), "palee_action_token", action_token)
        )
    end
  end

  # ADR-850: the first app builds with PaleeMessagingService (Android) and
  # PaleeMomentNotifications (iOS).
  @buttons_since {3, 1, 0}

  @doc "Whether an app build (its version, e.g. `3.1.0`) shows a push's buttons."
  def buttons_supported?(version) when is_binary(version) do
    case version |> String.split(".") |> Enum.map(&Integer.parse/1) do
      [{major, _}, {minor, _} | rest] ->
        patch =
          case rest do
            [{value, _} | _] -> value
            _none -> 0
          end

        {major, minor, patch} >= @buttons_since

      _other ->
        false
    end
  end

  def buttons_supported?(_version), do: false

  @doc "The iOS notification category of a set of buttons."
  def category(actions), do: "palee." <> Enum.map_join(actions, "+", & &1["action"])

  # The buttons and their token, when the message has both.
  defp buttons(message) do
    actions = Map.get(message, :actions) || Map.get(message, "actions")
    token = Map.get(message, :action_token) || Map.get(message, "action_token")

    with [_ | _] <- actions,
         true <- is_binary(token) and token != "",
         clean = for(%{} = item <- actions, button = button(item), do: button),
         [_ | _] <- clean do
      {clean, token}
    else
      _none -> nil
    end
  end

  defp button(item) do
    action = item["action"] || item[:action]
    title = item["title"] || item[:title]
    if is_binary(action) and is_binary(title), do: %{"action" => action, "title" => title}
  end

  @doc "The APNs request headers for an alert to `topic` (the app's bundle id)."
  def apns_headers(topic, provider_token, message \\ %{}) do
    headers = [
      {"authorization", "bearer " <> provider_token},
      {"apns-topic", topic},
      {"apns-push-type", "alert"},
      {"apns-priority", "10"}
    ]

    case tag(message) do
      nil -> headers
      tag -> headers ++ [{"apns-collapse-id", tag}]
    end
  end

  @doc """
  Reads an FCM response: 200 is delivered; `UNREGISTERED` (404) or an invalid
  registration token (400) mean the install is gone.
  """
  def fcm_result(200, _body), do: :ok
  def fcm_result(404, _body), do: {:error, :expired}

  def fcm_result(400, body) do
    if fcm_token_error?(body),
      do: {:error, :expired},
      else: {:error, {:http_error, 400, body}}
  end

  def fcm_result(status, body), do: {:error, {:http_error, status, body}}

  @doc """
  Reads an APNs response: 200 is delivered; 410, `BadDeviceToken`,
  `DeviceTokenNotForTopic` and `Unregistered` mean the token is gone.
  """
  def apns_result(200, _body), do: :ok
  def apns_result(410, _body), do: {:error, :expired}

  def apns_result(400, %{"reason" => reason})
      when reason in ["BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered"],
      do: {:error, :expired}

  def apns_result(status, body), do: {:error, {:http_error, status, body}}

  defp fcm_token_error?(%{"error" => %{"details" => details}}) when is_list(details) do
    Enum.any?(details, &(&1["errorCode"] == "UNREGISTERED")) or
      Enum.any?(details, fn detail ->
        Enum.any?(List.wrap(detail["fieldViolations"]), &(&1["field"] == "message.token"))
      end)
  end

  defp fcm_token_error?(%{"error" => %{"message" => message}}) when is_binary(message),
    do: String.contains?(message, "registration token")

  defp fcm_token_error?(_body), do: false

  defp data(message) do
    %{
      "url" => value(message, :url),
      "notification_id" => value(message, :notification_id)
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp put_tag(map, key, message) do
    case tag(message) do
      nil -> map
      tag -> Map.put(map, key, tag)
    end
  end

  # APNs refuses a collapse id over 64 bytes.
  defp tag(message) do
    case value(message, :tag) do
      tag when is_binary(tag) and byte_size(tag) <= 64 -> tag
      _other -> nil
    end
  end

  defp title(message), do: message |> value(:title) |> Kernel.||("Palee") |> cut(@title_limit)
  defp body(message), do: message |> value(:body) |> Kernel.||("") |> cut(@body_limit)

  defp value(message, key) do
    case Map.get(message, key) || Map.get(message, Atom.to_string(key)) do
      value when is_binary(value) and value != "" -> value
      _missing -> nil
    end
  end

  defp cut(text, limit) do
    if String.length(text) > limit,
      do: String.slice(text, 0, limit - 1) <> "…",
      else: text
  end
end
