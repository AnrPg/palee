defmodule Palee.Notifications do
  require Logger

  alias Palee.{Identity, Organizations}
  alias Palee.Notifications.Commands.DeleteNativePushToken
  alias Palee.Notifications.Commands.DeleteNotification
  alias Palee.Notifications.Commands.DeleteNotifications
  alias Palee.Notifications.Commands.DeletePushSubscription
  alias Palee.Notifications.Commands.DispatchNotification
  alias Palee.Notifications.Commands.EnqueueNotificationEvent
  alias Palee.Notifications.Commands.MarkAllRead
  alias Palee.Notifications.Commands.MarkNotificationRead
  alias Palee.Notifications.Commands.MarkNotificationsRead
  alias Palee.Notifications.Commands.ReplacePushKeys
  alias Palee.Notifications.Commands.RestoreNotification
  alias Palee.Notifications.Commands.RestoreNotifications
  alias Palee.Notifications.Commands.SaveNativePushToken
  alias Palee.Notifications.Commands.SavePushContact
  alias Palee.Notifications.Commands.SavePushSubscription
  alias Palee.Notifications.Domain.NotificationCategories
  alias Palee.Notifications.Domain.NotificationDedupe
  alias Palee.Notifications.Domain.NotificationFilter
  alias Palee.Notifications.Domain.NotificationPeople
  alias Palee.Notifications.NativePush
  alias Palee.Notifications.NativePushTokenStore
  alias Palee.Notifications.PushConfig
  alias Palee.Notifications.Queries.DeliversNotification
  alias Palee.Notifications.Queries.ListNativePushTokens
  alias Palee.Notifications.Queries.GetUnreadCount
  alias Palee.Notifications.Queries.ListInboxPage
  alias Palee.Notifications.Queries.GetPlatformPushStatus
  alias Palee.Notifications.Queries.GetPushSubscriptionStatus
  alias Palee.Notifications.Queries.ListPushSubscriptions
  alias Palee.Notifications.NotificationPreferenceStore
  alias Palee.Notifications.NotificationStore
  alias Palee.Notifications.PushSubscriptionStore
  alias Palee.Notifications.Queries.ListNotifications

  @community_types ~w(
    community_group_proposed community_group_approved community_group_declined
    community_group_join_requested community_group_join_approved community_group_archive_warning
    community_report_created community_club_join_requested community_club_join_approved
    community_squad_invited
  )

  @event_types ~w(
    community_event_waitlist_promoted community_event_cancelled community_event_changed
    community_event_reminder community_event_guest_joined community_event_trial_offer
    community_event_message community_event_cohost_request community_event_cohost_answered
  )

  @referral_types ~w(referral_progress referral_reward referral_review)

  @season_types ~w(season_requested season_confirmed season_declined season_cancelled)

  def create_notification(params), do: create_and_broadcast_notification(params)

  # ADR-123: push dispatch result -> {outcome, reason_class} for analytics.
  defdelegate classify_push_outcome(result),
    to: Palee.Notifications.Domain.PushDeliveryOutcome,
    as: :classify

  @doc "ADR-860: whether the person already got the notification keyed `key`."
  def has_dedupe_key?(user_id, key) when is_binary(user_id) and is_binary(key),
    do:
      NotificationStore.with_user_context(%{user_id: user_id}, fn ->
        NotificationStore.has_dedupe_key?(user_id, key)
      end)

  @doc "ADR-1000: the person's notifications of `type` since `since`, newest first (at most 10)."
  def recent_of_type(user_id, type, %DateTime{} = since) when is_atom(type),
    do:
      NotificationStore.with_user_context(%{user_id: user_id}, fn ->
        NotificationStore.recent_of_type(user_id, type, since)
      end)

  @doc "ADR-1040: how many live notifications of `type` the person got since `since`."
  def count_of_type_since(user_id, type, %DateTime{} = since) when is_atom(type),
    do:
      NotificationStore.with_user_context(%{user_id: user_id}, fn ->
        NotificationStore.count_of_type_since(user_id, type, since)
      end)

  @doc "ADR-1040: takes away the person's notifications keyed `key` (a removed tag)."
  def delete_by_dedupe_key(user_id, key, now \\ DateTime.utc_now())
      when is_binary(user_id) and is_binary(key) do
    count =
      NotificationStore.with_user_context(%{user_id: user_id}, fn ->
        NotificationStore.soft_delete_by_dedupe_key(user_id, key, now)
      end)

    if is_integer(count) and count > 0, do: broadcast_notification_changed(user_id)
    :ok
  end

  def list_for_user(user_id),
    do:
      NotificationStore.with_user_context(%{user_id: user_id}, fn ->
        ListNotifications.for_user(user_id)
      end)

  def list_inbox(user_id, params \\ %{}) do
    NotificationStore.with_user_context(%{user_id: user_id}, fn ->
      with {:ok, page} <- ListInboxPage.call(user_id, params) do
        {:ok,
         %{
           notifications: page.notifications,
           unread_count: GetUnreadCount.call(user_id),
           next_cursor: page.next_cursor,
           matching_count: page.matching_count
         }}
      end
    end)
  end

  @doc """
  Who each notification of an inbox page is about (ANR 2026-11-29), by
  notification id: one person, or up to three different people of a stack,
  newest first. Notifications about nobody are left out.
  """
  def subject_ids(user_id, notifications) do
    group_keys =
      for %{stack: %{key: key}} when is_binary(key) <- notifications, uniq: true, do: key

    payloads =
      NotificationStore.with_user_context(%{user_id: user_id}, fn ->
        NotificationStore.recent_payloads_in_groups(
          user_id,
          group_keys,
          NotificationPeople.max_people() * 4
        )
      end)

    notifications
    |> Enum.map(fn notification ->
      ids =
        case notification do
          %{stack: %{key: key}} when is_binary(key) ->
            NotificationPeople.stack_ids(Map.get(payloads, key, []), user_id)

          %{payload: payload} ->
            NotificationPeople.ids(payload, user_id)
        end

      {notification.id, ids}
    end)
    |> Enum.reject(fn {_id, ids} -> ids == [] end)
    |> Map.new()
  end

  @doc """
  The person's unread inbox count alone: what the bell shows on every screen,
  without loading a page of notifications.
  """
  def unread_count(user_id) do
    NotificationStore.with_user_context(%{user_id: user_id}, fn ->
      GetUnreadCount.call(user_id)
    end)
  end

  def mark_all_read(user_id) do
    marked_count =
      NotificationStore.with_user_context(%{user_id: user_id}, fn -> MarkAllRead.call(user_id) end)

    if marked_count > 0 do
      broadcast_notification_changed(user_id)
    end

    marked_count
  end

  def mark_read(user_id, notification_id) do
    case NotificationStore.with_user_context(%{user_id: user_id}, fn ->
           MarkNotificationRead.call(user_id, notification_id)
         end) do
      true ->
        broadcast_notification_changed(user_id)
        :ok

      false ->
        {:error, :not_found}
    end
  end

  @doc """
  ADR-460: the person deletes one of their notifications (soft delete: no
  client shows it again). Answers `{:error, :not_found}` for a notification
  that is not theirs.
  """
  def delete_notification(user_id, notification_id) do
    user_id
    |> in_user_context(fn -> DeleteNotification.call(user_id, notification_id) end)
    |> changed_or_not_found(user_id)
  end

  @doc "ADR-460: «Αναίρεση» of a delete, within the restore window only."
  def restore_notification(user_id, notification_id) do
    user_id
    |> in_user_context(fn -> RestoreNotification.call(user_id, notification_id) end)
    |> case do
      true ->
        broadcast_notification_changed(user_id)
        :ok

      false ->
        {:error, :notification_not_restorable}
    end
  end

  @doc "ADR-460: delete the ids given or every notification a filter matches."
  def delete_notifications(user_id, body) do
    case in_user_context(user_id, fn -> DeleteNotifications.call(user_id, body) end) do
      {:ok, count} = ok ->
        if count > 0, do: broadcast_notification_changed(user_id)
        ok

      {:error, _reason} = error ->
        error
    end
  end

  @doc "ADR-600: mark every notification a filter matches read (a stack's closed eye)."
  def mark_read_matching(user_id, body),
    do:
      user_id
      |> in_user_context(fn -> MarkNotificationsRead.call(user_id, body) end)
      |> changed(user_id)

  @doc "ADR-600: «Αναίρεση» of a stack's delete, within the restore window."
  def restore_notifications(user_id, body),
    do:
      user_id
      |> in_user_context(fn -> RestoreNotifications.call(user_id, body) end)
      |> changed(user_id)

  defp changed({:ok, count} = ok, user_id) do
    if count > 0, do: broadcast_notification_changed(user_id)
    ok
  end

  defp changed({:error, _reason} = error, _user_id), do: error

  defp in_user_context(user_id, fun),
    do: NotificationStore.with_user_context(%{user_id: user_id}, fun)

  defp changed_or_not_found(true, user_id) do
    broadcast_notification_changed(user_id)
    :ok
  end

  defp changed_or_not_found(false, _user_id), do: {:error, :not_found}

  def get_notification_organization_id(user_id, notification_id),
    do: NotificationStore.get_notification_organization_id(user_id, notification_id)

  def push_config do
    config = PushConfig.config()

    %{
      enabled: PushConfig.ready?(config),
      vapid_public_key: config.vapid_public_key,
      native_providers: NativePush.configured_providers()
    }
  end

  # ADR-171: push to the store apps (FCM on Android, APNs on iOS).

  @doc """
  Registers a store app install's push token for the person. Answers
  `{:error, :native_push_not_configured}` while the provider has no
  credentials, so nothing is stored that could not be used.
  """
  def register_native_push_token(user_id, attrs) when is_map(attrs) do
    provider = attr(attrs, :provider)

    if NativePush.configured?(provider) do
      NativePushTokenStore.with_user_context(%{user_id: user_id}, fn ->
        SaveNativePushToken.call(%{
          user_id: user_id,
          provider: provider,
          platform: attr(attrs, :platform),
          token: attr(attrs, :token),
          app_id: attr(attrs, :app_id),
          app_version: attr(attrs, :app_version),
          apns_environment:
            if(provider == "apns", do: attr(attrs, :apns_environment) || "production"),
          last_registered_at: DateTime.utc_now()
        })
      end)
    else
      {:error, :native_push_not_configured}
    end
  end

  def list_native_push_tokens(user_id),
    do:
      NativePushTokenStore.with_user_context(%{user_id: user_id}, fn ->
        ListNativePushTokens.call(user_id)
      end)

  def get_native_push_token(user_id, id),
    do:
      NativePushTokenStore.with_user_context(%{user_id: user_id}, fn ->
        ListNativePushTokens.get(user_id, id)
      end)

  def delete_native_push_token(user_id, token) when is_binary(token),
    do:
      NativePushTokenStore.with_user_context(%{user_id: user_id}, fn ->
        DeleteNativePushToken.call(user_id, token)
      end)

  def delete_native_push_token_by_id(user_id, id),
    do:
      NativePushTokenStore.with_user_context(%{user_id: user_id}, fn ->
        DeleteNativePushToken.by_id(user_id, id)
      end)

  defp attr(attrs, key) do
    case Map.get(attrs, key) || Map.get(attrs, Atom.to_string(key)) do
      value when is_binary(value) -> String.trim(value)
      _other -> nil
    end
  end

  # ADR-199: a person's per-category notification choices.
  def list_preferences(context) do
    case NotificationPreferenceStore.list(context) do
      choices when is_list(choices) -> {:ok, NotificationCategories.resolve(choices)}
      {:error, _reason} = error -> error
    end
  end

  def update_preference(context, category, params, now \\ DateTime.utc_now()) do
    with {:ok, pairs} <- NotificationCategories.parse_change(category, params),
         :ok <- NotificationPreferenceStore.put(context, category, pairs, now) do
      list_preferences(context)
    end
  end

  def notification_categories, do: NotificationCategories.category_ids()

  @doc "ADR-460: the most ids one bulk delete may name."
  def bulk_delete_max_ids, do: NotificationFilter.max_ids()

  @doc "ADR-460: seconds after a delete during which «Αναίρεση» may restore it."
  def restore_window_seconds, do: NotificationFilter.restore_window_seconds()

  @doc """
  ADR-392: whether the person wants `category` on `channel`, e.g. the
  booking email with its calendar invite (`"bookings"`, `"email"`).
  """
  def channel_enabled?(user_id, category, channel) when is_binary(user_id),
    do: DeliversNotification.category(user_id, category, channel)

  # ADR-277: the platform console's view of browser alerts. Callers are the
  # vendor pipeline; the device figures answer only to an active vendor.
  def platform_push_status(vendor_user_id),
    do: GetPlatformPushStatus.call(vendor_user_id)

  def save_push_contact(subject), do: SavePushContact.call(subject)

  def replace_push_keys(vendor_user_id),
    do: ReplacePushKeys.call(vendor_user_id)

  def save_push_subscription(user_id, attrs) do
    PushSubscriptionStore.with_user_context(%{user_id: user_id}, fn ->
      attrs
      |> unwrap_subscription_attrs()
      |> normalize_subscription_attrs(user_id)
      |> SavePushSubscription.call()
    end)
  end

  @doc """
  ADR-385: whether the app can reach the person: a web push subscription or
  a phone's push token. «Ενημέρωση συμμετεχόντων» sends an SMS only to
  people without one.
  """
  def reachable_in_app?(user_id) when is_binary(user_id),
    do: get_push_subscriptions(user_id) != [] or list_native_push_tokens(user_id) != []

  def get_push_subscriptions(user_id),
    do:
      PushSubscriptionStore.with_user_context(%{user_id: user_id}, fn ->
        ListPushSubscriptions.call(user_id)
      end)

  def get_push_subscription_status(user_id, endpoint) when is_binary(endpoint) do
    PushSubscriptionStore.with_user_context(%{user_id: user_id}, fn ->
      GetPushSubscriptionStatus.call(user_id, endpoint)
    end)
  end

  def delete_push_subscription(user_id, endpoint) when is_binary(endpoint) do
    PushSubscriptionStore.with_user_context(%{user_id: user_id}, fn ->
      DeletePushSubscription.call(user_id, endpoint)
    end)
  end

  def enqueue_event(event, payload), do: EnqueueNotificationEvent.call(event, payload)

  def dispatch_event(event, payload) when is_atom(event) and is_map(payload) do
    case enqueue_event(event, payload) do
      :ok ->
        :ok

      {:error, reason} ->
        log_notification_event_enqueue_failure(event, reason)

        process_event(Atom.to_string(event), payload)
    end
  end

  def process_event("booking_submitted", booking), do: enqueue_admins_new_booking(booking)

  def process_event("booking_resolved", %{"status" => "approved"} = booking),
    do: enqueue_member_booking_approved(booking)

  def process_event("booking_resolved", %{status: :approved} = booking),
    do: enqueue_member_booking_approved(booking)

  def process_event("booking_resolved", %{"status" => "rejected"} = booking),
    do: enqueue_member_booking_rejected(booking)

  def process_event("booking_resolved", %{status: :rejected} = booking),
    do: enqueue_member_booking_rejected(booking)

  def process_event("booking_timed_out", booking), do: enqueue_booking_timeout_alert(booking)

  def process_event("coaching_message", payload),
    do: enqueue_message_to_member(:coaching_message, payload)

  def process_event("box_message", payload), do: enqueue_message_to_member(:box_message, payload)

  # ADR-346: a box's automatic message (welcome, birthday...) in the bell.
  def process_event("box_automation", payload),
    do:
      deliver_notification(field(payload, :user_id), :box_automation, %{
        organization_id: field(payload, :organization_id),
        title: field(payload, :title),
        body: field(payload, :body),
        url: field(payload, :url) || "/",
        recipe: field(payload, :recipe),
        dedupe_key: field(payload, :dedupe_key)
      })

  def process_event("challenge_completed", payload), do: enqueue_challenge_completed(payload)

  # ADR-142: follows of people.
  def process_event("follow_requested", payload),
    do:
      enqueue_simple(:follow_requested, payload, %{
        follow_id: field(payload, :follow_id),
        follower_id: field(payload, :follower_id),
        follower_nickname: field(payload, :follower_nickname),
        dedupe_key: "follow_requested:#{field(payload, :follow_id)}",
        url: "/me/follow-requests"
      })

  # ADR-193 §2: a public person was followed at once.
  def process_event("new_follower", payload),
    do:
      enqueue_simple(:new_follower, payload, %{
        follow_id: field(payload, :follow_id),
        follower_id: field(payload, :follower_id),
        follower_nickname: field(payload, :follower_nickname),
        dedupe_key: "new_follower:#{field(payload, :follow_id)}",
        url: "/people/#{field(payload, :follower_id)}"
      })

  # ADR-193 §3: a message in a person conversation (who wrote, never what);
  # a conversation that landed in requests tells its recipient once.
  def process_event("person_message", payload),
    do:
      enqueue_simple(:person_message, payload, %{
        conversation_id: field(payload, :conversation_id),
        message_id: field(payload, :message_id),
        author_id: field(payload, :author_id),
        nickname: field(payload, :author_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: "/messages/#{field(payload, :conversation_id)}"
      })

  # ADR-282: someone wrote to the box; its inbox (or the coach brought in)
  # hears who, about what, and the opening of the message.
  def process_event("box_inbox_message", payload),
    do:
      enqueue_simple(:box_inbox_message, payload, %{
        thread_id: field(payload, :thread_id),
        message_id: field(payload, :message_id),
        sender_id: field(payload, :sender_id),
        nickname: field(payload, :sender_nickname),
        box_name: field(payload, :box_name),
        topic: field(payload, :topic),
        body: field(payload, :body),
        brought_in_by: field(payload, :brought_in_by),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  def process_event("message_request", payload),
    do:
      enqueue_simple(:message_request, payload, %{
        conversation_id: field(payload, :conversation_id),
        author_id: field(payload, :author_id),
        nickname: field(payload, :author_nickname),
        dedupe_key: "message_request:#{field(payload, :conversation_id)}",
        url: "/messages?folder=requests"
      })

  def process_event("follow_accepted", payload),
    do:
      enqueue_simple(:follow_accepted, payload, %{
        follow_id: field(payload, :follow_id),
        person_id: field(payload, :person_id),
        person_nickname: field(payload, :person_nickname),
        dedupe_key: "follow_accepted:#{field(payload, :follow_id)}",
        url: "/people/#{field(payload, :person_id)}"
      })

  # ADR-144: trials. Staff hear about new and cancelled trials; the person
  # hears the box's answer, a reminder before the class and a follow-up after.
  def process_event(type, payload)
      when type in ~w(trial_requested trial_booked trial_cancelled) do
    organization_id = field(payload, :organization_id)

    organization_id
    |> Organizations.list_staff_user_ids()
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(
             String.to_existing_atom(type),
             %{user_id: staff_id},
             trial_payload(type, payload, "staff:#{staff_id}", "/admin/trials")
           ) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  def process_event(type, payload)
      when type in ~w(trial_accepted trial_declined trial_reminder trial_follow_up trial_class_cancelled),
      do:
        enqueue_simple(
          String.to_existing_atom(type),
          payload,
          trial_payload(type, payload, "person", "/trials/#{field(payload, :trial_id)}")
        )

  # ADR-143: member groups, open clubs and reports. Each event names its one
  # recipient; the use case fans out to staff or a group's admins.
  def process_event(type, payload) when type in @community_types,
    do:
      enqueue_simple(
        String.to_existing_atom(type),
        payload,
        community_payload(type, payload)
      )

  # ADR-153: club events. Each event names its one recipient; the use case
  # fans out to the people going.
  def process_event(type, payload) when type in @event_types,
    do:
      enqueue_simple(
        String.to_existing_atom(type),
        payload,
        event_payload(type, payload)
      )

  # ADR-156: invites. The inviter hears each friend's step and their reward;
  # the box's owners and admins hear a referral waiting for approval.
  def process_event(type, payload) when type in @referral_types,
    do:
      enqueue_simple(
        String.to_existing_atom(type),
        payload,
        referral_payload(type, payload)
      )

  # ADR-167: seasons. Each event names its one recipient; the use case fans a
  # request out to the staff who confirm places and the season's coaches.
  def process_event(type, payload) when type in @season_types,
    do:
      enqueue_simple(
        String.to_existing_atom(type),
        payload,
        season_payload(type, payload)
      )

  # ADR-154: a saved Γύρω μου filter found something new (at most daily).
  def process_event("around_new_matches", payload),
    do:
      enqueue_simple(:around_new_matches, payload, %{
        filter_id: field(payload, :filter_id),
        filter_name: field(payload, :filter_name),
        count: field(payload, :count),
        dedupe_key: field(payload, :dedupe_key),
        url: "/around?filter=#{field(payload, :filter_id)}"
      })

  # ADR-400 follow-up: the coach's new skill ticks, told once per window.
  def process_event("rank_skills_checked", payload),
    do:
      enqueue_simple(:rank_skills_checked, payload, %{
        organization_id: field(payload, :organization_id),
        count: field(payload, :count),
        rank_name: field(payload, :rank_name),
        ranks: field(payload, :ranks),
        dedupe_key: field(payload, :dedupe_key),
        url: "/box/ranks"
      })

  # ADR-158: the opt-in reminder to take a new body measurement.
  def process_event("body_measure_reminder", payload),
    do:
      enqueue_simple(:body_measure_reminder, payload, %{
        weeks: field(payload, :weeks),
        dedupe_key: field(payload, :dedupe_key),
        url: "/journal/body/new"
      })

  # ADR-160: Buddy για στήριξη. Leaving or declining sends nothing.
  def process_event("buddy_invite", payload),
    do:
      enqueue_simple(:buddy_invite, payload, %{
        link_id: field(payload, :link_id),
        inviter_id: field(payload, :inviter_id),
        nickname: field(payload, :inviter_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/buddies"
      })

  def process_event("buddy_accepted", payload),
    do:
      enqueue_simple(:buddy_accepted, payload, %{
        link_id: field(payload, :link_id),
        buddy_id: field(payload, :buddy_id),
        nickname: field(payload, :buddy_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/buddies"
      })

  # Inside the buddy's quiet hours it lands in the inbox without a push.
  def process_event("support_request", payload),
    do:
      enqueue_simple(:support_request, payload, %{
        request_id: field(payload, :request_id),
        sender_id: field(payload, :sender_id),
        nickname: field(payload, :sender_nickname),
        message: field(payload, :message),
        quick_replies: field(payload, :quick_replies) || [],
        silent: field(payload, :silent) == true,
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/support-requests/#{field(payload, :request_id)}"
      })

  def process_event("support_reply", payload),
    do:
      enqueue_simple(:support_reply, payload, %{
        request_id: field(payload, :request_id),
        reply_id: field(payload, :reply_id),
        buddy_id: field(payload, :buddy_id),
        nickname: field(payload, :buddy_nickname),
        kind: field(payload, :kind),
        text: field(payload, :text),
        link_id: field(payload, :link_id),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/support-requests/#{field(payload, :request_id)}"
      })

  # ADR-160 §2: a message in the pair's buddy conversation. The push names
  # who wrote, never what.
  def process_event("buddy_message", payload),
    do:
      enqueue_simple(:buddy_message, payload, %{
        link_id: field(payload, :link_id),
        message_id: field(payload, :message_id),
        author_id: field(payload, :author_id),
        nickname: field(payload, :author_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/buddies/#{field(payload, :link_id)}/messages"
      })

  # ADR-169/ADR-280: a mutual like in the public deck; a message in the
  # pair's conversation (the push names who wrote, never what).
  def process_event("partner_match", payload),
    do:
      enqueue_simple(:partner_match, payload, %{
        match_id: field(payload, :match_id),
        nickname: field(payload, :partner_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: partner_url(field(payload, :match_id))
      })

  def process_event("partner_message", payload),
    do:
      enqueue_simple(:partner_message, payload, %{
        match_id: field(payload, :match_id),
        message_id: field(payload, :message_id),
        author_id: field(payload, :author_id),
        nickname: field(payload, :author_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: partner_url(field(payload, :match_id))
      })

  # ADR-280 verification: a sponsor is asked, a candidate got a vouch, the
  # Palee check was decided (or its selfie expired), a sponsor's pause.
  def process_event("partner_vouch_request", payload),
    do:
      enqueue_simple(:partner_vouch_request, payload, %{
        sponsorship_id: field(payload, :sponsorship_id),
        candidate_id: field(payload, :candidate_id),
        nickname: field(payload, :candidate_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: "/partners/vouch-requests"
      })

  def process_event("partner_vouched", payload),
    do:
      enqueue_simple(:partner_vouched, payload, %{
        sponsorship_id: field(payload, :sponsorship_id),
        sponsor_id: field(payload, :sponsor_id),
        nickname: field(payload, :sponsor_nickname),
        dedupe_key: field(payload, :dedupe_key),
        url: "/partners/verify"
      })

  def process_event("partner_verification_decided", payload),
    do:
      enqueue_simple(:partner_verification_decided, payload, %{
        request_id: field(payload, :request_id),
        outcome: field(payload, :outcome),
        reason: field(payload, :reason),
        dedupe_key: field(payload, :dedupe_key),
        url: "/partners/verify"
      })

  def process_event("partner_sponsor_penalty", payload),
    do:
      enqueue_simple(:partner_sponsor_penalty, payload, %{
        until: field(payload, :until),
        dedupe_key: field(payload, :dedupe_key),
        url: "/partners/vouch-requests"
      })

  # ADR-160 §4: the coach's Sunday wellness summary of a client who shares
  # it. Counts only; the craving moments stay on the client page.
  def process_event("coach_wellness_summary", payload),
    do:
      enqueue_simple(:coach_wellness_summary, payload, %{
        organization_id: field(payload, :organization_id),
        client_user_id: field(payload, :client_user_id),
        client_nickname: field(payload, :client_nickname),
        week_start: field(payload, :week_start),
        week_end: field(payload, :week_end),
        sleep_nights: field(payload, :sleep_nights),
        water_days: field(payload, :water_days),
        meal_days: field(payload, :meal_days),
        dedupe_key: field(payload, :dedupe_key),
        url: "/admin/users/#{field(payload, :client_user_id)}"
      })

  def process_event("support_no_reply_nudge", payload),
    do:
      enqueue_simple(:support_no_reply_nudge, payload, %{
        request_id: field(payload, :request_id),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/support-requests/#{field(payload, :request_id)}"
      })

  # Counts only, never times, causes or foods.
  def process_event("buddy_weekly_summary", payload),
    do:
      enqueue_simple(:buddy_weekly_summary, payload, %{
        member_id: field(payload, :member_id),
        nickname: field(payload, :member_nickname),
        week_start: field(payload, :week_start),
        week_end: field(payload, :week_end),
        hard_moments: field(payload, :hard_moments),
        overcome: field(payload, :overcome),
        support_requests: field(payload, :support_requests),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/buddies"
      })

  # ADR-159 (board 14, Q6): «Πώς πήγε;» once for a craving left open. The
  # push never names the craving; the page does, once unlocked.
  def process_event("craving_follow_up", payload),
    do:
      enqueue_simple(:craving_follow_up, payload, %{
        craving_id: field(payload, :craving_id),
        dedupe_key: field(payload, :dedupe_key),
        url: "/journal/wellbeing?craving=#{field(payload, :craving_id)}"
      })

  # ADR-1000: a Journal reminder or Sunday's «Η εβδομάδα σου». The template
  # was chosen by the policy; the names are people the person follows.
  def process_event(type, payload) when type in ["journal_nudge", "journal_weekly_recap"],
    do:
      enqueue_simple(
        String.to_existing_atom(type),
        payload,
        take_fields(payload, ~w(kind template names workouts entries streak dedupe_key url)a)
      )

  # ADR-1000: someone's first post, to their followers and coaches.
  def process_event("community_first_post", payload),
    do:
      enqueue_simple(
        :community_first_post,
        payload,
        take_fields(payload, ~w(author_id person_nickname post_id dedupe_key url)a)
      )

  # ADR-1040: someone tagged the person, or a box they run, in a text. One
  # per text (its dedupe key); `silent` keeps an `@all` inside its quiet
  # hours off the lock screen.
  def process_event("mentioned", payload),
    do:
      enqueue_simple(
        :mentioned,
        payload,
        take_fields(
          payload,
          ~w(author_id person_nickname source_kind source_id place box_name excerpt organization_id silent dedupe_key url)a
        )
      )

  # ADR-162 (board 17 extra): the whole-journal export is ready to download.
  def process_event("journal_export_ready", payload),
    do:
      enqueue_simple(:journal_export_ready, payload, %{
        export_id: field(payload, :export_id),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/settings#journal-export"
      })

  # ADR-161 (board 16, Q6): a device stopped syncing; once per spell.
  def process_event("device_sync_error", payload),
    do:
      enqueue_simple(:device_sync_error, payload, %{
        provider: field(payload, :provider),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/devices"
      })

  # ADR-159 (board 14, Q2): the opt-in afternoon water reminder.
  def process_event("water_reminder", payload),
    do:
      enqueue_simple(:water_reminder, payload, %{
        dedupe_key: field(payload, :dedupe_key),
        url: "/journal/wellbeing"
      })

  # ADR-155 (board 10, Q3): a person who is not a member scanned the door.
  # Staff who check people in hear about it, so the desk can follow up and
  # sell a walk-in or a trial; the caller keeps it to once an hour per
  # person and box, and the dedupe key holds that per staff member too.
  def process_event("check_in_visitor", payload) do
    organization_id = field(payload, :organization_id)
    visitor_id = field(payload, :visitor_id)

    organization_id
    |> Organizations.list_user_ids_with_capability(:check_in)
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(:check_in_visitor, %{user_id: staff_id}, %{
             organization_id: organization_id,
             scan_id: field(payload, :scan_id),
             visitor_id: visitor_id,
             person_nickname: field(payload, :person_nickname),
             box_name: field(payload, :box_name),
             location_name: field(payload, :location_name),
             scanned_at: field(payload, :scanned_at),
             scanned_when: field(payload, :scanned_when),
             trial_available: field(payload, :trial_available) in [true, "true"],
             dedupe_key:
               "check_in_visitor:#{organization_id}:#{visitor_id}:#{field(payload, :hour)}:#{staff_id}",
             url: field(payload, :url) || "/admin/check-in"
           }) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  # ADR-393: a WOD the person already performed was edited; the use case
  # names each recipient and the run or score their Journal opens on.
  def process_event("logged_workout_changed", payload),
    do:
      enqueue_simple(:logged_workout_changed, payload, %{
        organization_id: field(payload, :organization_id),
        workout_id: field(payload, :workout_id),
        workout_title: field(payload, :workout_title),
        holder: field(payload, :holder),
        holder_id: field(payload, :holder_id),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  # ADR-388: a trial request or question from the box's website. The use
  # case names each recipient (the lead's owner, else whoever handles
  # «Ενδιαφερόμενοι»).
  def process_event("site_request", payload),
    do:
      enqueue_simple(:site_request, payload, %{
        organization_id: field(payload, :organization_id),
        lead_id: field(payload, :lead_id),
        kind: field(payload, :kind),
        person_name: field(payload, :person_name),
        dedupe_key: "site_request:#{field(payload, :submission_id)}:#{field(payload, :user_id)}",
        url: "/admin/leads?lead=#{field(payload, :lead_id)}"
      })

  # ADR-397: the Palee team decided on a reported review. The reporter hears
  # the outcome; the author hears a hide or removal with its reasons.
  def process_event("box_review_report_decided", payload),
    do: enqueue_simple(:box_review_report_decided, payload, review_decision_payload(payload))

  def process_event("box_review_moderated", payload),
    do: enqueue_simple(:box_review_moderated, payload, review_decision_payload(payload))

  # ADR-530: once per box, to each staff member the use case names, when the
  # migration moved the box's website to «Αρένα».
  def process_event("site_template_changed", payload),
    do:
      enqueue_simple(:site_template_changed, payload, %{
        organization_id: field(payload, :organization_id),
        dedupe_key:
          "site_template_changed:#{field(payload, :organization_id)}:#{field(payload, :user_id)}",
        url: "/admin/settings/website"
      })

  # ADR-220: a member is leaving the box. The staff who manage billing hear
  # the last day and the reason, once per leave.
  def process_event("member_leaving", payload) do
    organization_id = field(payload, :organization_id)
    member_id = field(payload, :member_user_id)

    organization_id
    |> Organizations.list_user_ids_with_capability(:manage_billing)
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(:member_leaving, %{user_id: staff_id}, %{
             organization_id: organization_id,
             member_user_id: member_id,
             person_nickname: field(payload, :person_nickname),
             leaving_on: field(payload, :leaving_on),
             reason: field(payload, :reason),
             dedupe_key: "member_leaving:#{field(payload, :left_at)}:#{member_id}:#{staff_id}",
             # ADR-784: what they keep and still owe is on «Οικονομικά».
             url: "/admin/users/#{member_id}?tab=finance"
           }) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  # ADR-633: a new «Το θέλω» and the package rule's start go to the staff
  # who take payments; the queue holds «Ενεργοποίηση» and «Απόρριψη».
  def process_event("package_requested", payload) do
    organization_id = field(payload, :organization_id)
    request_id = field(payload, :package_request_id)

    organization_id
    |> Organizations.list_user_ids_with_capability(:take_payments)
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(:package_requested, %{user_id: staff_id}, %{
             organization_id: organization_id,
             package_request_id: request_id,
             member_user_id: field(payload, :member_user_id),
             person_nickname: field(payload, :person_nickname),
             package_name: field(payload, :package_name),
             price_cents: field(payload, :price_cents),
             currency: field(payload, :currency),
             free: field(payload, :free) == true,
             dedupe_key: "package_requested:#{request_id}:#{staff_id}",
             # ADR-784 (ANR pick 7): one person's money opens their profile's
             # «Οικονομικά», where the request is answered too.
             url: "/admin/users/#{field(payload, :member_user_id)}?tab=finance"
           }) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  def process_event("package_rule_started", payload) do
    organization_id = field(payload, :organization_id)

    organization_id
    |> Organizations.list_user_ids_with_capability(:take_payments)
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(:package_rule_started, %{user_id: staff_id}, %{
             organization_id: organization_id,
             count: field(payload, :count),
             ends_on: field(payload, :ends_on),
             dedupe_key:
               "package_rule_started:#{organization_id}:#{field(payload, :ends_on)}:#{staff_id}",
             url: "/admin/finance?tab=queues&queue=awaiting"
           }) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  def process_event("package_request_declined", payload),
    do:
      enqueue_simple(:package_request_declined, payload, %{
        organization_id: field(payload, :organization_id),
        package_request_id: field(payload, :package_request_id),
        package_name: field(payload, :package_name),
        reason: field(payload, :reason),
        cancelled_bookings: field(payload, :cancelled_bookings),
        box_name: field(payload, :box_name),
        dedupe_key: "package_request_declined:#{field(payload, :package_request_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-681: the box activated the package the person asked for.
  def process_event("package_request_activated", payload),
    do:
      enqueue_simple(:package_request_activated, payload, %{
        organization_id: field(payload, :organization_id),
        package_request_id: field(payload, :package_request_id),
        package_name: field(payload, :package_name),
        box_name: field(payload, :box_name),
        free: field(payload, :free) == true,
        dedupe_key: "package_request_activated:#{field(payload, :package_request_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-746 (ANR pick 7A): another coach took a box screen that showed your
  # class; the link opens your class's remote, where «Στην οθόνη» retakes it.
  def process_event("box_screen_taken", payload),
    do:
      enqueue_simple(:box_screen_taken, payload, %{
        organization_id: field(payload, :organization_id),
        screen_id: field(payload, :screen_id),
        screen_name: field(payload, :screen_name),
        taken_by: field(payload, :taken_by),
        slot_id: field(payload, :slot_id),
        dedupe_key: "box_screen_taken:#{field(payload, :screen_id)}:#{field(payload, :taken_at)}",
        url: field(payload, :url)
      })

  def process_event("package_rule_grace", payload),
    do:
      enqueue_simple(:package_rule_grace, payload, %{
        organization_id: field(payload, :organization_id),
        ends_on: field(payload, :ends_on),
        box_name: field(payload, :box_name),
        dedupe_key:
          "package_rule_grace:#{field(payload, :organization_id)}:#{field(payload, :user_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-552: «Ζήτα να γίνεις μέλος». The staff who manage memberships hear
  # of a new request; the person hears the box's answer.
  def process_event("join_requested", payload) do
    organization_id = field(payload, :organization_id)
    request_id = field(payload, :join_request_id)

    organization_id
    |> Organizations.list_user_ids_with_capability(:manage_memberships)
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(:join_requested, %{user_id: staff_id}, %{
             organization_id: organization_id,
             join_request_id: request_id,
             person_nickname: field(payload, :person_nickname),
             box_name: field(payload, :box_name),
             dedupe_key: "join_requested:#{request_id}:#{staff_id}",
             url: "/admin/users?join_requests=1"
           }) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  # ADR-871: a person asks their box for another relation; staff who manage
  # memberships answer it in Χρήστες.
  def process_event("box_relation_requested", payload) do
    organization_id = field(payload, :organization_id)
    request_id = field(payload, :box_relation_request_id)

    organization_id
    |> Organizations.list_user_ids_with_capability(:manage_memberships)
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case enqueue_simple(:box_relation_requested, %{user_id: staff_id}, %{
             organization_id: organization_id,
             box_relation_request_id: request_id,
             person_id: field(payload, :person_id),
             person_nickname: field(payload, :person_nickname),
             to_relation: field(payload, :to_relation),
             box_name: field(payload, :box_name),
             dedupe_key: "box_relation_requested:#{request_id}:#{staff_id}",
             url: "/admin/users?relation_requests=1"
           }) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  # ADR-871: the person's relation changed (packages, an accepted request,
  # or its day came), or the box declined their request.
  def process_event("box_relation_changed", payload),
    do:
      enqueue_simple(:box_relation_changed, payload, %{
        organization_id: field(payload, :organization_id),
        relation: field(payload, :relation),
        reason: field(payload, :reason),
        package_names: field(payload, :package_names) || [],
        box_name: field(payload, :box_name),
        provider_kind: field(payload, :provider_kind),
        dedupe_key:
          "box_relation_changed:#{field(payload, :organization_id)}:#{field(payload, :user_id)}:#{field(payload, :relation)}:#{field(payload, :reason)}:#{Date.utc_today()}",
        url: "/box"
      })

  def process_event("box_relation_request_declined", payload),
    do:
      enqueue_simple(:box_relation_request_declined, payload, %{
        organization_id: field(payload, :organization_id),
        box_relation_request_id: field(payload, :box_relation_request_id),
        to_relation: field(payload, :to_relation),
        box_name: field(payload, :box_name),
        dedupe_key: "box_relation_request_declined:#{field(payload, :box_relation_request_id)}",
        url: "/me/clubs"
      })

  # ADR-580: a box invites a follower to become a box member; the box page
  # holds the invitation («Γίνε μέλος», «Όχι, ευχαριστώ»).
  def process_event("follower_invited", payload),
    do:
      enqueue_simple(:follower_invited, payload, %{
        organization_id: field(payload, :organization_id),
        follower_invite_id: field(payload, :follower_invite_id),
        box_name: field(payload, :box_name),
        message: field(payload, :message),
        dedupe_key: "follower_invited:#{field(payload, :follower_invite_id)}",
        url: "/b/#{field(payload, :box_slug)}"
      })

  def process_event(type, payload) when type in ~w(join_request_accepted join_request_declined),
    do:
      enqueue_simple(String.to_existing_atom(type), payload, %{
        organization_id: field(payload, :organization_id),
        join_request_id: field(payload, :join_request_id),
        box_name: field(payload, :box_name),
        dedupe_key: "#{type}:#{field(payload, :join_request_id)}",
        url: "/b/#{field(payload, :box_slug)}"
      })

  # ADR-595: the box ended the person's box membership.
  def process_event("box_membership_ended", payload),
    do:
      enqueue_simple(:box_membership_ended, payload, %{
        organization_id: field(payload, :organization_id),
        box_name: field(payload, :box_name),
        access_until: field(payload, :access_until),
        dedupe_key:
          "box_membership_ended:#{field(payload, :left_at)}:#{field(payload, :user_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-660: staff removed the member's package.
  def process_event("package_removed", payload),
    do:
      enqueue_simple(:package_removed, payload, %{
        organization_id: field(payload, :organization_id),
        box_name: field(payload, :box_name),
        package_name: field(payload, :package_name),
        replacement_package_name: field(payload, :replacement_package_name),
        cancelled_bookings: field(payload, :cancelled_bookings),
        reason: field(payload, :reason),
        dedupe_key: "package_removed:#{field(payload, :removal_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-770: staff saved a change of the member's package for its holders:
  # what changes now and from which day the rest applies.
  def process_event("package_terms_changed", payload),
    do:
      enqueue_simple(:package_terms_changed, payload, %{
        organization_id: field(payload, :organization_id),
        box_name: field(payload, :box_name),
        package_name: field(payload, :package_name),
        now_count: field(payload, :now_count),
        next_on: field(payload, :next_on),
        dedupe_key:
          "package_terms_changed:#{field(payload, :term_change_id)}:#{field(payload, :subscription_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-795: the member's first session came and the package changed while
  # it waited: they see what changed and start it with «Το κατάλαβα».
  def process_event("package_start_review", payload),
    do:
      enqueue_simple(:package_start_review, payload, %{
        organization_id: field(payload, :organization_id),
        box_name: field(payload, :box_name),
        package_name: field(payload, :package_name),
        severity: field(payload, :severity),
        start_id: field(payload, :start_id),
        dedupe_key: "package_start_review:#{field(payload, :start_id)}",
        url: "/me/payments?box=#{field(payload, :box_slug)}"
      })

  # ADR-690: the Palee team adopted or merged a workout type the box made.
  def process_event("workout_kind_adopted", payload),
    do:
      enqueue_simple(:workout_kind_adopted, payload, %{
        organization_id: field(payload, :organization_id),
        box_name: field(payload, :box_name),
        label: field(payload, :label),
        target: field(payload, :target),
        decision: field(payload, :decision),
        workouts: field(payload, :workouts),
        dedupe_key:
          "workout_kind_adopted:#{field(payload, :kind_id)}:#{field(payload, :user_id)}",
        url: "/admin/settings#workout-types"
      })

  def process_event("workout_rejected", payload), do: enqueue_workout_rejected(payload)
  def process_event("athlete_message_sent", payload), do: enqueue_athlete_message(payload)
  def process_event("chat_message", payload), do: enqueue_chat_message(payload)
  def process_event("workout_moved", payload), do: enqueue_workout_moved(payload)
  def process_event("workout_assigned", payload), do: enqueue_workout_assigned(payload)

  def process_event("workout_assignment_requested", payload),
    do: enqueue_workout_assignment_requested(payload)

  def process_event("review_submitted", payload), do: enqueue_review_submitted(payload)
  def process_event("invoice_issued", payload), do: enqueue_invoice_issued(payload)
  def process_event("payment_reminder", payload), do: enqueue_payment_reminder(payload)

  def process_event("booking_waitlist_promoted", payload),
    do:
      enqueue_simple(:booking_waitlist_promoted, payload, %{
        class_name: field(payload, :class_name),
        scheduled_at: field(payload, :scheduled_at),
        booking_id: field(payload, :booking_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        status: field(payload, :status),
        url: "/box/schedule"
      })

  # ADR-790: staff put the member on a full class's waitlist.
  def process_event("booking_waitlisted_by_staff", payload),
    do:
      enqueue_simple(:booking_waitlisted_by_staff, payload, %{
        organization_id: field(payload, :organization_id),
        booking_id: field(payload, :booking_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        class_name: field(payload, :class_name),
        class_starts_at: field(payload, :class_starts_at),
        position: field(payload, :position),
        dedupe_key: "booking_waitlisted_by_staff:#{field(payload, :booking_id)}",
        url: "/box/schedule?open_slot=#{field(payload, :scheduled_class_id)}"
      })

  # ADR-904: staff cancelled the member's seat (or took them off the waitlist).
  def process_event("booking_cancelled_by_staff", payload),
    do:
      enqueue_simple(:booking_cancelled_by_staff, payload, %{
        organization_id: field(payload, :organization_id),
        booking_id: field(payload, :booking_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        class_name: field(payload, :class_name),
        class_starts_at: field(payload, :class_starts_at),
        waitlisted: field(payload, :waitlisted) == true,
        dedupe_key: "booking_cancelled_by_staff:#{field(payload, :booking_id)}",
        url: "/box/schedule?open_slot=#{field(payload, :scheduled_class_id)}"
      })

  # ADR-200: staff cancelled a class the member had a place in.
  def process_event("class_cancelled", payload),
    do:
      enqueue_simple(:class_cancelled, payload, %{
        organization_id: field(payload, :organization_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        class_name: field(payload, :class_name),
        class_starts_at: field(payload, :class_starts_at),
        reason: field(payload, :reason),
        dedupe_key:
          "class_cancelled:#{field(payload, :scheduled_class_id)}:#{field(payload, :cancelled_at)}",
        url: "/box/schedule"
      })

  # ADR-860: the class's cancel was undone after the member heard of it;
  # their place is back (once per class and cancel).
  def process_event("class_restored", payload),
    do:
      enqueue_simple(:class_restored, payload, %{
        organization_id: field(payload, :organization_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        class_name: field(payload, :class_name),
        class_starts_at: field(payload, :class_starts_at),
        dedupe_key:
          "class_restored:#{field(payload, :scheduled_class_id)}:#{field(payload, :cancelled_at)}",
        url: "/box/schedule"
      })

  # ADR-252: staff asked the member to sign a document.
  def process_event("document_signature_requested", payload),
    do:
      enqueue_simple(:document_signature_requested, payload, %{
        template_id: field(payload, :template_id),
        title: field(payload, :title),
        business_name: field(payload, :business_name),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/documents"
      })

  # ADR-252: the member's health certificate expires soon (once per expiry).
  def process_event("health_certificate_expiring", payload),
    do:
      enqueue_simple(:health_certificate_expiring, payload, %{
        expires_on: field(payload, :expires_on),
        business_name: field(payload, :business_name),
        dedupe_key: field(payload, :dedupe_key),
        url: "/me/documents"
      })

  def process_event("package_expiring", payload),
    do:
      enqueue_simple(:package_expiring, payload, %{
        package_name: field(payload, :package_name),
        ends_on: field(payload, :ends_on),
        days: field(payload, :days),
        subscription_id: field(payload, :subscription_id),
        url: "/me/payments"
      })

  # ADR-098 coaching notifications.
  def process_event("form_review_submitted", payload),
    do:
      enqueue_simple(:form_review_submitted, payload, %{
        form_review_id: field(payload, :form_review_id),
        client_nickname: field(payload, :client_nickname),
        exercise_name: field(payload, :exercise_name),
        url: "/admin/coaching?tab=form-reviews"
      })

  def process_event("form_review_completed", payload),
    do:
      enqueue_simple(:form_review_completed, payload, %{
        form_review_id: field(payload, :form_review_id),
        exercise_name: field(payload, :exercise_name),
        url: "/box/coach"
      })

  # ADR-176: a class still without its WOD on its day. The use case fans out
  # to the staff who can link one; each event names one recipient.
  def process_event("class_workout_missing", payload),
    do:
      enqueue_simple(:class_workout_missing, payload, %{
        organization_id: field(payload, :organization_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        class_name: field(payload, :class_name),
        class_starts_at: field(payload, :class_starts_at),
        class_when: field(payload, :class_when),
        alert: field(payload, :alert),
        published: field(payload, :published),
        dedupe_key: field(payload, :dedupe_key),
        url: "/admin/schedule?open_slot=#{field(payload, :scheduled_class_id)}"
      })

  # ADR-850: «Πριν & μετά το τμήμα». The application layer decided who is
  # owed which moment; the payload carries the class, the buttons' token and
  # the link.
  def process_event(type, payload)
      when type in ["class_starting_soon", "class_how_did_it_go"],
      do:
        enqueue_simple(
          String.to_existing_atom(type),
          payload,
          take_fields(payload, ~w(
            organization_id scheduled_class_id booking_id class_name class_starts_at
            class_when opening checked_in action_token dedupe_key url
          )a)
        )

  # ADR-850: «Αργώ λίγο», one per person and class, to whoever runs it.
  def process_event("class_member_late", payload),
    do:
      enqueue_simple(:class_member_late, payload, %{
        organization_id: field(payload, :organization_id),
        scheduled_class_id: field(payload, :scheduled_class_id),
        member_user_id: field(payload, :member_user_id),
        person_nickname: field(payload, :person_nickname),
        class_name: field(payload, :class_name),
        class_starts_at: field(payload, :class_starts_at),
        class_when: field(payload, :class_when),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  # ADR-187: a person asked for a password reset; each event names one of
  # the people who can handle it.
  def process_event("password_reset_requested", payload),
    do:
      enqueue_simple(:password_reset_requested, payload, %{
        request_id: field(payload, :request_id),
        person_handle: field(payload, :person_handle),
        person_name: field(payload, :person_name),
        dedupe_key: field(payload, :dedupe_key),
        url: "/password-resets?request=#{field(payload, :request_id)}"
      })

  def process_event("password_reset_completed", payload),
    do: enqueue_simple(:password_reset_completed, payload, %{url: "/me/settings#security"})

  # ADR-184 follow-up: a demo business nobody used for a while will be
  # archived; once per idle spell, to each owner.
  def process_event("business_demo_idle", payload),
    do:
      enqueue_simple(:business_demo_idle, payload, %{
        organization_id: field(payload, :organization_id),
        business_name: field(payload, :business_name),
        business_kind: field(payload, :business_kind),
        days_left: field(payload, :days_left),
        archive_on: field(payload, :archive_on),
        dedupe_key: field(payload, :dedupe_key),
        url: "/admin"
      })

  # ADR-212: the SMTP key expires soon (or has); to each vendor, once a day
  # at most (the dedupe key carries the date).
  def process_event("email_key_expiring", payload),
    do:
      enqueue_simple(:email_key_expiring, payload, %{
        expires_on: field(payload, :expires_on),
        days_left: field(payload, :days_left),
        dedupe_key: field(payload, :dedupe_key),
        url: "/platform"
      })

  def process_event("coaching_reply_overdue", payload),
    do:
      enqueue_simple(:coaching_reply_overdue, payload, %{
        thread_id: field(payload, :thread_id),
        client_nickname: field(payload, :client_nickname),
        due_at: field(payload, :due_at),
        url: "/admin/coaching?tab=replies"
      })

  def process_event("nutrition_plan_updated", payload),
    do:
      enqueue_simple(:nutrition_plan_updated, payload, %{
        title: field(payload, :title),
        url: "/box/coach"
      })

  # ADR-229: a coach or the box's staff changed the person's weekly goal.
  def process_event("training_goal_updated", payload),
    do:
      enqueue_simple(:training_goal_updated, payload, %{
        target: field(payload, :target),
        set_by_role: field(payload, :set_by_role),
        set_by_nickname: field(payload, :set_by_nickname),
        url: "/me/settings#training-schedule"
      })

  def process_event("appointment_booked", payload),
    do:
      enqueue_simple(:appointment_booked, payload, %{
        organization_id: field(payload, :organization_id),
        slot_id: field(payload, :slot_id),
        kind: field(payload, :kind),
        starts_at: field(payload, :starts_at),
        client_nickname: field(payload, :client_nickname),
        url: "/admin/appointments"
      })

  def process_event("appointment_cancelled", payload),
    do:
      enqueue_simple(:appointment_cancelled, payload, %{
        organization_id: field(payload, :organization_id),
        slot_id: field(payload, :slot_id),
        kind: field(payload, :kind),
        starts_at: field(payload, :starts_at),
        url: field(payload, :url) || "/box/appointments"
      })

  # ADR-100: owners and admins see when a coach takes an athlete.
  def process_event("coach_client_assigned", payload),
    do:
      enqueue_simple(:coach_client_assigned, payload, %{
        coach_nickname: field(payload, :coach_nickname),
        client_nickname: field(payload, :client_nickname),
        client_user_id: field(payload, :client_user_id),
        # ADR-860: the same news taken back by an undo.
        undone: field(payload, :undone) == true,
        url: "/admin/users/#{field(payload, :client_user_id)}"
      })

  # ADR-101: a coach learns which admin read which note, and when.
  def process_event("coach_note_viewed", payload),
    do:
      enqueue_simple(:coach_note_viewed, payload, %{
        note_id: field(payload, :note_id),
        reader_nickname: field(payload, :reader_nickname),
        client_nickname: field(payload, :client_nickname),
        read_at: field(payload, :read_at),
        url: "/admin/users/#{field(payload, :client_user_id)}"
      })

  # ADR-104: a machine needs a repair, or a consumable is running out.
  def process_event("inventory_repair_needed", payload),
    do:
      enqueue_simple(:inventory_repair_needed, payload, %{
        machine_id: field(payload, :machine_id),
        machine_name: field(payload, :machine_name),
        kind: field(payload, :kind),
        severity: field(payload, :severity),
        symptom: field(payload, :symptom),
        body: field(payload, :body),
        url: "/admin/inventory?tab=machines"
      })

  # ADR-290: a janitor left points of a room's visual checklist not cleaned.
  def process_event("cleaning_point_not_cleaned", payload),
    do:
      enqueue_simple(:cleaning_point_not_cleaned, payload, %{
        entry_id: field(payload, :entry_id),
        space_id: field(payload, :space_id),
        space_name: field(payload, :space_name),
        count: field(payload, :count),
        notes: field(payload, :notes),
        url: "/admin/cleaning"
      })

  def process_event("inventory_stock_low", payload),
    do:
      enqueue_simple(:inventory_stock_low, payload, %{
        supply_id: field(payload, :supply_id),
        supply_name: field(payload, :supply_name),
        status: field(payload, :status),
        quantity: field(payload, :quantity),
        days_left: field(payload, :days_left),
        note: field(payload, :note),
        level: field(payload, :level),
        place: field(payload, :place),
        url: "/admin/inventory?tab=supplies"
      })

  # ADR-190: the e-shop.
  def process_event("shop_stock_low", payload),
    do:
      enqueue_simple(:shop_stock_low, payload, %{
        product_id: field(payload, :product_id),
        variant_id: field(payload, :variant_id),
        product_title: field(payload, :product_title),
        variant_title: field(payload, :variant_title),
        status: field(payload, :status),
        available: field(payload, :available),
        days_left: field(payload, :days_left),
        url: "/admin/shop?tab=stock"
      })

  def process_event("shop_order_placed", payload),
    do:
      enqueue_simple(:shop_order_placed, payload, %{
        order_id: field(payload, :order_id),
        order_number: field(payload, :order_number),
        total_cents: field(payload, :total_cents),
        currency: field(payload, :currency),
        url: "/admin/shop?tab=orders"
      })

  # ADR-260: a declined saved-card charge; deduplicated per charge attempt.
  def process_event("payment_failed", payload),
    do: enqueue_payment_notice(:payment_failed, payload)

  def process_event("payment_needs_attention", payload),
    do: enqueue_payment_notice(:payment_needs_attention, payload)

  # ADR-273: a fiscal connection stopped working; to the staff who manage
  # billing, once a day at most per connection (the dedupe key has the date).
  def process_event("fiscal_connection_failed", payload),
    do:
      enqueue_simple(:fiscal_connection_failed, payload, %{
        connection: field(payload, :connection),
        error_code: field(payload, :error_code),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  # ADR-452: documents that did not reach the tax authority (refused or out
  # of attempts); to the staff who manage billing, once a day at most.
  def process_event("fiscal_documents_not_reported", payload),
    do:
      enqueue_simple(:fiscal_documents_not_reported, payload, %{
        connection: field(payload, :connection),
        count: field(payload, :count),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  # ADR-379: Palee turned off a failing webhook; to each person who manages
  # settings, once per turn-off (the dedupe key has the endpoint and time).
  def process_event("webhook_disabled", payload),
    do:
      enqueue_simple(:webhook_disabled, payload, %{
        host: field(payload, :host),
        reason: field(payload, :reason),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  # ADR-760 (ANR 12B): to each owner, once per box and day (the dedupe key
  # has both); title and body come written in the owner's language.
  def process_event("activity_log_digest", payload),
    do:
      enqueue_simple(:activity_log_digest, payload, %{
        organization_id: field(payload, :organization_id),
        date: field(payload, :date),
        total: field(payload, :total),
        counts: field(payload, :counts),
        title: field(payload, :title),
        body: field(payload, :body),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })

  def process_event("shop_order_ready", payload),
    do:
      enqueue_simple(:shop_order_ready, payload, %{
        order_id: field(payload, :order_id),
        order_number: field(payload, :order_number),
        pickup_location_id: field(payload, :pickup_location_id),
        url: "/box/shop/orders/#{field(payload, :order_id)}"
      })

  def process_event("shop_order_reminder", payload),
    do:
      enqueue_simple(:shop_order_reminder, payload, %{
        order_id: field(payload, :order_id),
        order_number: field(payload, :order_number),
        pickup_code: field(payload, :pickup_code),
        pickup_location_id: field(payload, :pickup_location_id),
        url: "/box/shop/orders/#{field(payload, :order_id)}"
      })

  def process_event("shop_order_cancelled", payload),
    do:
      enqueue_simple(:shop_order_cancelled, payload, %{
        order_id: field(payload, :order_id),
        order_number: field(payload, :order_number),
        reason: field(payload, :reason),
        url: "/box/shop/orders/#{field(payload, :order_id)}"
      })

  def process_event("shop_back_in_stock", payload),
    do:
      enqueue_simple(:shop_back_in_stock, payload, %{
        product_id: field(payload, :product_id),
        variant_id: field(payload, :variant_id),
        product_title: field(payload, :product_title),
        variant_title: field(payload, :variant_title),
        url: "/box/shop/product/#{field(payload, :product_id)}"
      })

  def process_event("inventory_digest", payload),
    do:
      enqueue_simple(:inventory_digest, payload, %{
        date: field(payload, :date),
        reported_low: field(payload, :reported_low),
        low_stock: field(payload, :low_stock),
        critical_stock: field(payload, :critical_stock),
        service_due: field(payload, :service_due),
        service_soon: field(payload, :service_soon),
        machines_down: field(payload, :machines_down),
        machine_notes: field(payload, :machine_notes),
        highlights: field(payload, :highlights),
        url: "/admin/inventory"
      })

  def process_event("subscription_expiring", payload),
    do: enqueue_subscription_notice(:subscription_expiring, payload)

  def process_event("subscription_grace", payload),
    do: enqueue_subscription_notice(:subscription_grace, payload)

  def process_event("access_ended", payload),
    do: enqueue_subscription_notice(:access_ended, payload)

  def process_event(_event, _payload), do: {:error, :bad_request}

  def propagate_nickname_change(old_nickname, new_nickname),
    do: NotificationStore.propagate_nickname_change(old_nickname, new_nickname)

  def enqueue_admins_new_booking(booking),
    do: enqueue_for_users(staff_recipients(booking), :booking_pending, booking)

  def enqueue_member_booking_approved(booking),
    do: enqueue_for_users([%{id: field(booking, :user_id)}], :booking_approved, booking)

  def enqueue_member_booking_rejected(booking),
    do: enqueue_for_users([%{id: field(booking, :user_id)}], :booking_rejected, booking)

  def enqueue_booking_timeout_alert(booking),
    do: enqueue_for_users(staff_recipients(booking), :booking_timeout, booking)

  @doc """
  A coaching message or a message from the box reached a member (ADR-140
  §6): unlike chat, it shows in the member's inbox.
  """
  def enqueue_message_to_member(type, payload)
      when type in [:coaching_message, :box_message] and is_map(payload) do
    user_id = field(payload, :user_id)

    payload =
      payload
      |> Map.put_new(:dedupe_key, "#{type}:#{field(payload, :message_id)}")
      |> Map.put_new(:url, "/messages?thread=#{field(payload, :thread_id)}")

    case deliver_notification(user_id, type, payload) do
      {:ok, _notification} -> :ok
      :ok -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def enqueue_chat_message(payload) when is_map(payload) do
    user_id = field(payload, :user_id)

    payload =
      payload
      |> Map.put_new(
        :dedupe_key,
        field(payload, :dedupe_key) || "chat-message:#{field(payload, :message_id)}"
      )
      |> Map.put_new(:url, "/messages?thread=#{field(payload, :thread_id)}")

    case deliver_notification(user_id, :chat_message, payload) do
      {:ok, _notification} -> :ok
      :ok -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def enqueue_challenge_completed(payload) when is_map(payload) do
    user_id = field(payload, :user_id)

    payload =
      payload
      |> Map.put_new(:url, "/#challenges")
      |> Map.put_new(:dedupe_key, challenge_completed_dedupe_key(user_id, payload))

    case deliver_notification(user_id, :challenge_completed, payload) do
      {:ok, _notification} ->
        :ok

      :ok ->
        :ok

      {:error, reason} = error ->
        Logger.error(
          "challenge_completed delivery failed user_id=#{user_id} reason=#{inspect(reason)}"
        )

        error
    end
  end

  def enqueue_workout_changed(user_id, payload) do
    case deliver_notification(user_id, :workout_changed, payload) do
      {:ok, _notification} -> :ok
      {:error, {:push_enqueue_failed, _notification, _reason}} -> :ok
      {:error, _changeset} -> {:error, :notification_failed}
    end
  end

  def enqueue_workout_deleted(user_id, payload) do
    case deliver_notification(user_id, :workout_deleted, payload) do
      {:ok, _notification} -> :ok
      {:error, {:push_enqueue_failed, _notification, _reason}} -> :ok
      {:error, _changeset} -> {:error, :notification_failed}
    end
  end

  def enqueue_workout_rejected(payload) do
    assigned_workout_id = field(payload, :assigned_workout_id)
    workout_title = field(payload, :workout_title)
    athlete_nickname = field(payload, :athlete_nickname)
    scheduled_for = field(payload, :scheduled_for)

    url =
      case scheduled_for do
        nil ->
          "/admin/coaching-assignments?open_assignment=#{assigned_workout_id}"

        # Assignments are normalized with ISO-8601 string dates (and job args
        # are JSON), so accept both a Date and its string form.
        date ->
          "/admin/coaching-assignments?open_assignment=#{assigned_workout_id}&date=#{iso_date(date)}"
      end

    payload
    |> staff_recipients()
    |> Enum.each(fn admin ->
      result =
        deliver_notification(admin.id, :workout_rejected, %{
          organization_id: field(payload, :organization_id),
          assigned_workout_id: assigned_workout_id,
          workout_title: workout_title,
          athlete_nickname: athlete_nickname,
          url: url
        })

      unless delivered?(result) do
        Logger.error(
          "workout_rejected delivery failed admin_id=#{admin.id} assigned_workout_id=#{assigned_workout_id}"
        )
      end
    end)

    :ok
  end

  defp iso_date(%Date{} = date), do: Date.to_iso8601(date)
  defp iso_date(date) when is_binary(date), do: date

  def enqueue_athlete_message(payload) do
    sender_nickname = field(payload, :sender_nickname)
    body = field(payload, :body)
    context_url = field(payload, :context_url) || "/"

    payload
    |> staff_recipients()
    |> Enum.each(fn admin ->
      result =
        deliver_notification(admin.id, :athlete_message, %{
          sender_id: field(payload, :sender_id),
          sender_nickname: sender_nickname,
          body: body,
          context_url: context_url,
          url: context_url
        })

      unless delivered?(result) do
        Logger.error(
          "athlete_message delivery failed admin_id=#{admin.id} sender_nickname=#{sender_nickname}"
        )
      end
    end)

    :ok
  end

  def enqueue_workout_moved(payload) do
    assigned_workout_id = field(payload, :assigned_workout_id)
    athlete_nickname = field(payload, :athlete_nickname)
    workout_title = field(payload, :workout_title)
    from_date = field(payload, :from_date)
    to_date = field(payload, :to_date)

    url =
      "/admin/coaching-assignments?open_assignment=#{assigned_workout_id}&date=#{to_date}"

    payload
    |> staff_recipients()
    |> Enum.each(fn admin ->
      result =
        deliver_notification(admin.id, :workout_moved, %{
          assigned_workout_id: assigned_workout_id,
          athlete_nickname: athlete_nickname,
          workout_title: workout_title,
          from_date: from_date,
          to_date: to_date,
          url: url
        })

      unless delivered?(result) do
        Logger.error(
          "workout_moved delivery failed admin_id=#{admin.id} assigned_workout_id=#{assigned_workout_id}"
        )
      end
    end)

    :ok
  end

  def enqueue_workout_assigned(payload) when is_map(payload) do
    assignment_id = field(payload, :assignment_id)
    batch_at = field(payload, :notification_batch_at) || DateTime.utc_now()

    payload
    |> field(:athlete_ids)
    |> List.wrap()
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn athlete_id, :ok ->
      # ADR-785: a class variant also opens its class, booked or not.
      offer = field(payload, :class_offer)
      class_link = offer || field(payload, :class_variant_slot)

      result =
        deliver_notification(athlete_id, :workout_assigned, %{
          assignment_id: assignment_id,
          workout_title: field(payload, :workout_title),
          scheduled_for: field(payload, :scheduled_for),
          dedupe_key: NotificationDedupe.batch_key(athlete_id, :workout_assigned, batch_at),
          # ADR-746: a WOD for a class the member has not booked opens that
          # class, where «Κράτηση» books it.
          class_slot_id: offer && field(offer, :slot_id),
          # ADR-785: a class variant is told in the bell only.
          class_variant: field(payload, :class_variant) == true,
          silent: field(payload, :class_variant) == true,
          url:
            if(class_link,
              do:
                "/box/schedule?open_slot=#{field(class_link, :slot_id)}&open_day=#{field(class_link, :day)}",
              else: "/box/workouts"
            )
        })

      if delivered?(result), do: {:cont, :ok}, else: {:halt, result}
    end)
  end

  def enqueue_workout_assignment_requested(payload) when is_map(payload) do
    request_id = field(payload, :request_id)
    athlete_id = field(payload, :athlete_id)
    athlete_nickname = field(payload, :athlete_nickname)
    requested_for = field(payload, :requested_for)
    note = field(payload, :note)
    dedupe_id = request_id || "#{athlete_id}:#{requested_for}"
    url = "/admin/coaching-assignments?date=#{requested_for}"

    payload
    |> field(:admin_ids)
    |> case do
      nil -> {:error, :organization_context_required}
      admin_ids -> List.wrap(admin_ids)
    end
    |> case do
      {:error, reason} ->
        {:error, reason}

      admin_ids ->
        admin_ids
        |> Enum.uniq()
        |> Enum.reduce_while(:ok, fn admin_id, :ok ->
          result =
            deliver_notification(admin_id, :workout_assignment_requested, %{
              organization_id: field(payload, :organization_id),
              athlete_id: athlete_id,
              athlete_nickname: athlete_nickname,
              requested_for: requested_for,
              note: note,
              dedupe_key: "workout-assignment-requested:#{admin_id}:#{dedupe_id}",
              url: url
            })

          if delivered?(result), do: {:cont, :ok}, else: {:halt, result}
        end)
    end
  end

  def enqueue_review_submitted(payload) when is_map(payload) do
    review_id = field(payload, :review_id)

    payload
    |> staff_recipients()
    |> Enum.reduce_while(:ok, fn admin, :ok ->
      result =
        deliver_notification(admin.id, :review_submitted, %{
          review_id: review_id,
          user_id: field(payload, :user_id),
          target_type: field(payload, :target_type),
          target_id: field(payload, :target_id),
          rating: field(payload, :rating),
          body: field(payload, :body),
          dedupe_key: "review-submitted:#{admin.id}:#{review_id}",
          url: "/admin/reviews"
        })

      if delivered?(result), do: {:cont, :ok}, else: {:halt, result}
    end)
  end

  def enqueue_invoice_issued(invoice) when is_map(invoice) do
    user_id = field(invoice, :user_id)
    invoice_number = field(invoice, :invoice_number)
    total_cents = field(invoice, :total_cents)
    due_date = field(invoice, :due_date)
    invoice_id = field(invoice, :id)

    payload = %{
      invoice_id: invoice_id,
      invoice_number: invoice_number,
      total_cents: total_cents,
      due_date: due_date,
      url: "/me/payments"
    }

    case deliver_notification(user_id, :invoice_issued, payload) do
      {:ok, _notification} ->
        :ok

      :ok ->
        :ok

      {:error, reason} = error ->
        Logger.error(
          "invoice_issued delivery failed user_id=#{user_id} invoice_id=#{invoice_id} reason=#{inspect(reason)}"
        )

        error
    end
  end

  def enqueue_payment_reminder(payload) when is_map(payload) do
    user_id = field(payload, :user_id)
    outstanding_cents = field(payload, :outstanding_balance_cents) || 0

    notification_payload = %{
      outstanding_balance_cents: outstanding_cents,
      url: "/me/payments"
    }

    case deliver_notification(user_id, :payment_reminder, notification_payload) do
      {:ok, _notification} ->
        :ok

      :ok ->
        :ok

      {:error, reason} = error ->
        Logger.error(
          "payment_reminder delivery failed user_id=#{user_id} reason=#{inspect(reason)}"
        )

        error
    end
  end

  defp trial_payload(type, payload, audience, default_url) do
    trial_id = field(payload, :trial_id)

    %{
      organization_id: field(payload, :organization_id),
      trial_id: trial_id,
      person_nickname: field(payload, :person_nickname),
      box_name: field(payload, :box_name),
      class_name: field(payload, :class_name),
      class_starts_at: field(payload, :class_starts_at),
      class_when: field(payload, :class_when),
      decline_reason: field(payload, :decline_reason),
      dedupe_key: "#{type}:#{trial_id}:#{audience}",
      url: field(payload, :url) || default_url
    }
  end

  defp community_payload(type, payload) do
    club_id = field(payload, :club_id)
    group_id = field(payload, :group_id)

    {dedupe, url} =
      case type do
        "community_group_proposed" ->
          {group_id, "/admin/community"}

        "community_group_declined" ->
          {group_id, "/clubs/#{club_id}"}

        "community_group_join_requested" ->
          {"#{group_id}:#{field(payload, :person_id)}", "/clubs/#{club_id}/groups/#{group_id}"}

        "community_group_archive_warning" ->
          {"#{group_id}:#{field(payload, :warned_on)}", "/clubs/#{club_id}/groups/#{group_id}"}

        "community_report_created" ->
          {"#{field(payload, :target_type)}:#{field(payload, :target_id)}",
           "/admin/community?tab=reports"}

        "community_club_join_requested" ->
          {"#{club_id}:#{field(payload, :person_id)}", "/admin/community?tab=clubs"}

        "community_club_join_approved" ->
          {club_id, "/clubs/#{club_id}"}

        "community_squad_invited" ->
          {"#{group_id}:#{field(payload, :user_id)}", "/clubs/#{club_id}/squads/#{group_id}"}

        _group_answer ->
          {group_id, "/clubs/#{club_id}/groups/#{group_id}"}
      end

    %{
      organization_id: field(payload, :organization_id),
      club_id: club_id,
      club_name: field(payload, :club_name),
      group_id: group_id,
      group_name: field(payload, :group_name),
      person_nickname: field(payload, :person_nickname),
      target_type: field(payload, :target_type),
      reason: field(payload, :reason),
      dedupe_key: "#{type}:#{dedupe}",
      url: url
    }
  end

  defp season_payload(type, payload) do
    season_id = field(payload, :season_id)

    url =
      if type == "season_requested",
        do: "/admin/finance?tab=seasons&season=#{season_id}",
        else: "/box?season=#{season_id}"

    %{
      organization_id: field(payload, :organization_id),
      season_id: season_id,
      season_title: field(payload, :season_title),
      starts_on: field(payload, :starts_on),
      person_nickname: field(payload, :person_nickname),
      box_name: field(payload, :box_name),
      enrollment_status: field(payload, :enrollment_status),
      reason: field(payload, :reason),
      dedupe_key: "#{type}:#{season_id}:#{field(payload, :enrollment_id)}:#{field(payload, :at)}",
      url: url
    }
  end

  defp event_payload(type, payload) do
    event_id = field(payload, :event_id)

    %{
      organization_id: field(payload, :organization_id),
      club_id: field(payload, :club_id),
      event_id: event_id,
      event_title: field(payload, :event_title),
      event_starts_at: field(payload, :event_starts_at),
      event_when: field(payload, :event_when),
      time_zone: field(payload, :time_zone),
      changes: field(payload, :changes),
      reason: field(payload, :reason),
      person_nickname: field(payload, :person_nickname),
      box_name: field(payload, :box_name),
      message: field(payload, :message),
      answer: field(payload, :answer),
      dedupe_key: "#{type}:#{event_id}:#{field(payload, :dedupe)}",
      url: field(payload, :url) || "/events/#{event_id}"
    }
  end

  # ADR-156: the member's notices open «Φέρε φίλο» › «Οι προσκλήσεις σου»
  # at that box (board 11 Q2 B); staff's open the Finance › Συστάσεις queue.
  defp referral_payload(type, payload) do
    attribution_id = field(payload, :attribution_id)
    box = field(payload, :box) || %{}
    box_slug = field(box, :box_slug)

    mine =
      if box_slug,
        do: "/me/referrals?tab=invites&box=#{URI.encode_www_form(box_slug)}",
        else: "/me/referrals?tab=invites"

    {dedupe, url} =
      case type do
        "referral_progress" -> {"#{attribution_id}:#{field(payload, :stage)}", mine}
        "referral_reward" -> {"#{attribution_id}:#{field(payload, :reward_status)}", mine}
        "referral_review" -> {attribution_id, "/admin/marketing/referrals"}
      end

    %{
      organization_id: field(payload, :organization_id),
      attribution_id: attribution_id,
      stage: field(payload, :stage),
      reward_status: field(payload, :reward_status),
      person_nickname: field(payload, :person_nickname),
      referrer_nickname: field(payload, :referrer_nickname),
      box_name: field(box, :box_name),
      box_slug: box_slug,
      dedupe_key: "#{type}:#{dedupe}",
      url: field(payload, :url) || url
    }
  end

  # ADR-097 notifications with a fixed payload shape.
  defp review_decision_payload(payload) do
    %{
      organization_id: field(payload, :organization_id),
      review_id: field(payload, :review_id),
      outcome: field(payload, :outcome),
      ground: field(payload, :ground),
      dedupe_key: field(payload, :dedupe_key),
      url: field(payload, :url)
    }
  end

  defp enqueue_simple(type, payload, notification_payload) do
    user_id = field(payload, :user_id)

    case deliver_notification(user_id, type, stringify_values(notification_payload)) do
      {:ok, _notification} ->
        :ok

      :ok ->
        :ok

      {:error, reason} = error ->
        Logger.error("#{type} delivery failed user_id=#{user_id} reason=#{inspect(reason)}")
        error
    end
  end

  # Sent to the client whose subscription ends; deduplicated per subscription
  # so a retried job never notifies twice.
  def enqueue_subscription_notice(type, payload) when is_map(payload) do
    user_id = field(payload, :user_id)

    notification_payload =
      payload
      |> Map.take([
        :package_name,
        :ends_on,
        :days_left,
        :grace_days,
        :grace_until,
        :reason,
        :cancelled_bookings,
        :followup
      ])
      |> Map.merge(%{
        url: "/me/payments",
        dedupe_key: dedupe_key(type, payload)
      })

    case deliver_notification(user_id, type, notification_payload) do
      {:ok, _notification} ->
        :ok

      :ok ->
        :ok

      {:error, reason} = error ->
        Logger.error("#{type} delivery failed user_id=#{user_id} reason=#{inspect(reason)}")
        error
    end
  end

  defp stringify_values(payload) do
    Map.new(payload, fn
      {key, %DateTime{} = value} ->
        {key, DateTime.to_iso8601(value)}

      {key, %Date{} = value} ->
        {key, Date.to_iso8601(value)}

      {key, value} when is_atom(value) and not is_nil(value) and not is_boolean(value) ->
        {key, Atom.to_string(value)}

      pair ->
        pair
    end)
  end

  # Access can be lost more than once per membership (renew, lapse again), so
  # that notice is unique per day rather than per subscription.
  defp dedupe_key(:access_ended, payload),
    do: "access_ended:#{field(payload, :membership_id)}:#{Date.utc_today()}"

  # ADR-500: the end-day and follow-up reminders are further steps of the same
  # subscription's schedule, so each gets its own key (a follow-up one per day).
  defp dedupe_key(type, payload) do
    base = "#{type}:#{field(payload, :subscription_id)}"

    case field(payload, :notice) do
      :end_day -> base <> ":end_day"
      :renewal_followup -> base <> ":followup:#{Date.utc_today()}"
      _first -> base
    end
  end

  @doc """
  Removes the staff's `booking_pending` notifications for a booking that is no
  longer pending (withdrawn by the member).

  TD-092: notifications are owner-only under RLS, so a delete issued in the
  member's (or a job's) session never reached the staff's rows. The staff of
  the booking's organization are resolved server-side and each recipient's
  rows are removed in that recipient's own scope, limited to the organization.
  """
  def delete_booking_pending_notifications(organization_id, booking_id)
      when is_binary(organization_id) do
    organization_id
    |> Organizations.list_staff_user_ids()
    |> Enum.reduce_while(:ok, fn staff_id, :ok ->
      case NotificationStore.with_user_context(
             %{organization_id: organization_id, user_id: staff_id},
             fn -> NotificationStore.delete_booking_pending_for_booking(booking_id) end
           ) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  def delete_booking_pending_notifications(_organization_id, _booking_id), do: :ok

  def create_booking_notification_once(user_id, type, booking) do
    case deliver_notification(user_id, type, booking_payload(user_id, type, booking)) do
      {:ok, _notification} -> :ok
      :ok -> :ok
      {:error, reason} -> {:error, {:notification_failed, reason}}
    end
  end

  defp enqueue_for_users(users, type, booking) do
    Enum.reduce_while(users, :ok, fn user, :ok ->
      case create_booking_notification_once(user.id, type, booking) do
        :ok ->
          {:cont, :ok}

        {:error, reason} = error ->
          Logger.error(
            "booking notification delivery failed user_id=#{user.id} type=#{type} booking_id=#{field(booking, :id)} reason=#{inspect(reason)}"
          )

          {:halt, error}
      end
    end)
  end

  defp booking_payload(user_id, type, booking) do
    scheduled_class = nested_map(booking, :scheduled_class)
    class_type = scheduled_class && nested_map(scheduled_class, :class_type)

    payload = %{
      booking_id: field(booking, :id),
      # TD-092: tenant provenance, so the row can be found again in the
      # organization's scope (pending-notice cleanup) and push links are org-scoped.
      organization_id: field(booking, :organization_id),
      scheduled_class_id: field(booking, :scheduled_class_id),
      scheduled_at: scheduled_class && field(scheduled_class, :scheduled_at),
      class_type_id: scheduled_class && field(scheduled_class, :class_type_id),
      class_type_name: class_type && field(class_type, :name),
      user_id: field(booking, :user_id),
      status: to_string(field(booking, :status)),
      admin_message: field(booking, :admin_message),
      dedupe_key: NotificationDedupe.booking_key(user_id, type, field(booking, :id)),
      url: "/box/schedule"
    }

    if type == :booking_approved do
      batch_at = field(booking, :notification_batch_at) || DateTime.utc_now()

      Map.put(payload, :dedupe_key, NotificationDedupe.batch_key(user_id, type, batch_at))
    else
      payload
    end
  end

  defp deliver_notification(user_id, type, payload) do
    reader =
      case Identity.find_by_id(user_id) do
        %{preferred_locale: locale} = account when is_binary(locale) ->
          %{locale: locale, time_zone: Map.get(account, :time_zone)}

        _missing ->
          %{locale: "en"}
      end

    case DispatchNotification.call(user_id, type, payload, reader) do
      :ok ->
        :ok

      {:ok, notification} = ok ->
        broadcast_notification_changed(notification.user_id)
        emit_delivered(notification)
        ok

      {:error, {:push_enqueue_failed, notification, _reason}} = error ->
        broadcast_notification_changed(notification.user_id)
        emit_delivered(notification)
        error

      {:error, _reason} = error ->
        error
    end
  end

  defp normalize_subscription_attrs(attrs, user_id) do
    keys = Map.get(attrs, :keys) || Map.get(attrs, "keys") || %{}

    %{
      user_id: user_id,
      endpoint: Map.get(attrs, :endpoint) || Map.get(attrs, "endpoint"),
      expiration_time: Map.get(attrs, :expiration_time) || Map.get(attrs, "expiration_time"),
      p256dh_key: Map.get(keys, :p256dh) || Map.get(keys, "p256dh"),
      auth_key: Map.get(keys, :auth) || Map.get(keys, "auth")
    }
  end

  defp unwrap_subscription_attrs(attrs) when is_map(attrs) do
    Map.get(attrs, :push_subscription) ||
      Map.get(attrs, "push_subscription") ||
      Map.get(attrs, :body) ||
      Map.get(attrs, "body") ||
      attrs
  end

  defp broadcast_notification_changed(user_id) do
    Palee.AfterCommit.broadcast(
      Palee.PubSub,
      "notifications:changed",
      {:notifications_changed, %{user_id: user_id}}
    )
  end

  # ADR-123: a new in-app notification row is the in-app delivery. Emitted as
  # telemetry (not a call into Analytics) so this context stays independent;
  # Palee.Application.RecordNotificationDelivered records it.
  defp emit_delivered(notification) do
    :telemetry.execute([:palee, :notification, :delivered], %{count: 1}, %{
      notification_id: notification.id,
      user_id: notification.user_id,
      organization_id: Map.get(notification, :organization_id),
      type: Map.get(notification, :type),
      channel: "in_app"
    })
  end

  defp create_and_broadcast_notification(params) do
    user_id = Map.get(params, :user_id) || Map.get(params, "user_id")

    case NotificationStore.with_user_context(%{user_id: user_id}, fn ->
           Palee.Notifications.Commands.CreateNotification.call(params)
         end) do
      {:ok, notification} = ok ->
        case notification do
          skipped when skipped in [:duplicate, :suppressed] ->
            :ok

          _notification ->
            broadcast_notification_changed(notification.user_id)
            emit_delivered(notification)
            ok
        end

      {:error, _changeset} = error ->
        error
    end
  end

  defp delivered?({:ok, _notification}), do: true
  defp delivered?(:ok), do: true
  defp delivered?(_result), do: false

  defp log_notification_event_enqueue_failure(_event, :oban_unavailable) do
    if Application.get_env(:palee, :start_oban, true) do
      Logger.error("notification_event_enqueue_failed reason=:oban_unavailable")
    else
      Logger.debug("notification_event_enqueue_skipped reason=:oban_disabled")
    end
  end

  defp log_notification_event_enqueue_failure(event, reason) do
    Logger.error("notification_event_enqueue_failed event=#{event} reason=#{inspect(reason)}")
  end

  # Like `field/2` for several keys, keeping `false` values.
  defp take_fields(map, keys) do
    # `false` is a value here («checked_in»), so no filter may test it.
    keys
    |> Enum.map(&{&1, fetch_field(map, &1)})
    |> Enum.reject(fn {_key, value} -> value == :missing end)
    |> Map.new()
  end

  defp fetch_field(map, key) do
    case Map.fetch(map, key) do
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key), :missing)
    end
  end

  defp field(map, key) when is_map(map) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp staff_recipients(payload) do
    case field(payload, :organization_id) do
      organization_id when is_binary(organization_id) ->
        organization_id
        |> Organizations.list_staff_user_ids()
        |> Enum.map(&%{id: &1})

      _missing ->
        []
    end
  end

  defp nested_map(map, key) do
    case field(map, key) do
      value when is_map(value) -> value
      _ -> nil
    end
  end

  defp challenge_completed_dedupe_key(user_id, payload) do
    NotificationDedupe.challenge_completed_key(user_id, field(payload, :challenge_id))
  end

  # ADR-117 reviewed tenant export/purge. This context owns its table list and
  # retention policy; the shared executor only runs what this policy declares,
  # always inside a RepoContext session for the purge's tenant.
  def tenant_data_policy, do: Palee.Notifications.Domain.TenantDataPolicy.policy()

  def tenant_data_inventory(context),
    do: Palee.TenantData.TableStore.inventory(tenant_data_policy(), context)

  def export_tenant_data(context, mode \\ :full),
    do: Palee.TenantData.TableStore.export(tenant_data_policy(), context, mode)

  def purge_tenant_data(context),
    do: Palee.TenantData.TableStore.purge(tenant_data_policy(), context)

  # ADR-196: a partner notice opens the match's chat, or the inbox's Partners
  # segment when the match is unknown (there is no `/partners` index page).
  defp partner_url(match_id) when is_binary(match_id) and match_id != "",
    do: "/partners/#{match_id}"

  defp partner_url(_match_id), do: "/messages?filter=partners"

  defp enqueue_payment_notice(type, payload),
    do:
      enqueue_simple(type, payload, %{
        payment_id: field(payload, :payment_id),
        amount_cents: field(payload, :amount_cents),
        currency: field(payload, :currency),
        description: field(payload, :description),
        final: field(payload, :final),
        dedupe_key: field(payload, :dedupe_key),
        url: field(payload, :url)
      })
end
