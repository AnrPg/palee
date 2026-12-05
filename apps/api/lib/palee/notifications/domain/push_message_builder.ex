defmodule Palee.Notifications.Domain.PushMessageBuilder do
  alias Palee.Organizations.Domain.AdminPath

  @type localizer :: (String.t(), map() -> String.t())

  def build(type, payload, localize \\ &default_localize/2)

  def build(type, payload, localize) when is_atom(type),
    do: build(to_string(type), payload, localize)

  def build("booking_pending", payload, localize) do
    %{
      title: localize.("New booking request", %{}),
      body: payload["body"] || booking_body(payload, localize),
      url: payload["url"] || "/box/schedule"
    }
  end

  def build("booking_approved", payload, localize) do
    %{
      title: localize.("Class bookings approved", %{}),
      body:
        payload["body"] ||
          localize.("Your coach approved one or more class booking requests.", %{}),
      url: payload["url"] || "/box/schedule"
    }
  end

  # ADR-746: a WOD for a class the member has not booked yet.
  def build("workout_assigned", %{"class_slot_id" => slot_id} = payload, localize)
      when is_binary(slot_id) and slot_id != "" do
    %{
      title: localize.("New workouts assigned", %{}),
      body:
        localize.(
          "Your coach gave you your own WOD for a class. Open it to book your place.",
          %{}
        ),
      url: payload["url"] || "/box/schedule"
    }
  end

  def build("workout_assigned", payload, localize) do
    %{
      title: localize.("New workouts assigned", %{}),
      body: payload["body"] || localize.("Your coach assigned one or more workouts to you.", %{}),
      url: payload["url"] || "/box/workouts"
    }
  end

  def build("booking_rejected", payload, localize) do
    %{
      title: localize.("Booking rejected", %{}),
      body: payload["body"] || booking_body(payload, localize),
      url: payload["url"] || "/box/schedule"
    }
  end

  def build("booking_timeout", payload, localize) do
    %{
      title: localize.("Booking timed out", %{}),
      body: payload["body"] || booking_body(payload, localize),
      url: payload["url"] || "/box/schedule"
    }
  end

  def build("workout_note", payload, localize) do
    note = payload["note"] || %{}

    parts =
      [note["selected_text"], note["note_text"]]
      |> Enum.filter(&(is_binary(&1) and &1 != ""))

    %{
      title: localize.("Workout annotation", %{}),
      body:
        Enum.join(parts, " · ")
        |> default_to(localize.("A workout annotation needs review.", %{})),
      url: payload["url"] || execution_url(payload)
    }
  end

  def build("workout_changed", payload, localize) do
    %{
      title: localize.("Workout changed", %{}),
      body: payload["body"] || localize.("Your coach changed a scheduled workout.", %{}),
      url: payload["url"] || "/"
    }
  end

  def build("workout_deleted", payload, localize) do
    %{
      title: localize.("Workout removed", %{}),
      body: payload["body"] || localize.("Your coach removed a scheduled workout.", %{}),
      url: payload["url"] || "/"
    }
  end

  def build("workout_rejected", payload, localize) do
    nickname = payload["athlete_nickname"] || localize.("An athlete", %{})
    title = payload["workout_title"] || localize.("a workout", %{})

    %{
      title: localize.("Workout rejected", %{}),
      body:
        payload["body"] ||
          localize.("%{nickname} rejected %{title}.", %{nickname: nickname, title: title}),
      url: payload["url"] || "/box/workouts"
    }
  end

  def build("workout_moved", payload, localize) do
    %{
      title: localize.("Workout rescheduled", %{}),
      body: payload["body"] || localize.("An athlete rescheduled their workout.", %{}),
      url: payload["url"] || "/box/workouts"
    }
  end

  def build("workout_assignment_requested", payload, localize) do
    nickname = payload["athlete_nickname"] || localize.("An athlete", %{})
    requested_for = payload["requested_for"] || localize.("a requested date", %{})
    note = payload["note"]

    body =
      localize.("%{nickname} requested a workout assignment for %{requested_for}.", %{
        nickname: nickname,
        requested_for: requested_for
      })

    %{
      title: localize.("Workout assignment requested", %{}),
      body: append_note(body, note),
      url:
        payload["url"] ||
          admin_url("/admin/coaching-assignments?date=#{requested_for}", payload)
    }
  end

  def build("review_submitted", payload, localize) do
    rating = payload["rating"]
    target_type = payload["target_type"] || localize.("general", %{})

    body =
      if is_integer(rating) do
        localize.("A %{target_type} review was submitted with a %{rating}/5 rating.", %{
          target_type: target_type,
          rating: rating
        })
      else
        localize.("A new %{target_type} review needs attention.", %{target_type: target_type})
      end

    %{
      title: localize.("New review submitted", %{}),
      body: payload["body"] || body,
      url: payload["url"] || admin_url("/admin/reviews", payload)
    }
  end

  def build("athlete_message", payload, localize) do
    nickname = payload["sender_nickname"] || localize.("An athlete", %{})

    %{
      title: localize.("Message from %{nickname}", %{nickname: nickname}),
      body:
        payload["body"] || localize.("%{nickname} sent you a message.", %{nickname: nickname}),
      url: payload["url"] || payload["context_url"] || "/"
    }
  end

  def build("coaching_message", payload, localize) do
    %{
      title: localize.("Message from your coach", %{}),
      body: payload["body"] || localize.("Your coach sent you a message.", %{}),
      url: payload["url"] || "/box/coach"
    }
  end

  def build("box_message", payload, localize) do
    %{
      title: localize.("Message from the box", %{}),
      body: payload["body"] || localize.("Your box sent you a message.", %{}),
      url: payload["url"] || "/"
    }
  end

  # ADR-346: the recipe's text, already written in the reader's language.
  def build("box_automation", payload, localize) do
    %{
      title: payload["title"] || localize.("Message from the box", %{}),
      body: payload["body"] || localize.("Your box sent you a message.", %{}),
      url: payload["url"] || "/"
    }
  end

  def build("follow_requested", payload, localize) do
    %{
      title: localize.("Follow request", %{}),
      body:
        localize.("%{nickname} wants to follow you.", %{nickname: payload["follower_nickname"]}),
      url: payload["url"] || "/me/follow-requests"
    }
  end

  def build("new_follower", payload, localize) do
    %{
      title: localize.("New follower", %{}),
      body:
        localize.("%{nickname} started following you.", %{
          nickname: payload["follower_nickname"] || ""
        }),
      url: payload["url"] || "/people/#{payload["follower_id"]}"
    }
  end

  # ADR-193 §3: who wrote, never what (lock-screen safe).
  def build("person_message", payload, localize) do
    nickname = payload["nickname"] || ""

    %{
      title: localize.("Message from %{nickname}", %{nickname: nickname}),
      body: localize.("%{nickname} sent you a message.", %{nickname: nickname}),
      url: payload["url"] || "/messages"
    }
  end

  # ADR-282: a message to the box's inbox; a coach brought in hears by whom.
  def build("box_inbox_message", payload, localize) do
    bindings = %{nickname: payload["nickname"] || "", box: payload["box_name"] || ""}

    title =
      if payload["brought_in_by"],
        do: localize.("%{by} brought you into a conversation", %{by: payload["brought_in_by"]}),
        else: localize.("%{nickname} wrote to %{box}", bindings)

    %{
      title: title,
      body: payload["body"] || localize.("%{nickname} sent the box a message.", bindings),
      url: payload["url"] || "/messages?filter=clubs"
    }
  end

  def build("message_request", payload, localize) do
    %{
      title: localize.("Message request", %{}),
      body:
        localize.("%{nickname} wants to send you a message.", %{
          nickname: payload["nickname"] || ""
        }),
      url: payload["url"] || "/messages?folder=requests"
    }
  end

  def build("follow_accepted", payload, localize) do
    %{
      title: localize.("Follow request accepted", %{}),
      body: localize.("You now follow %{nickname}.", %{nickname: payload["person_nickname"]}),
      url: payload["url"] || "/people/#{payload["person_id"]}"
    }
  end

  # ADR-144: trials.
  def build("trial_requested", payload, localize) do
    %{
      title: localize.("Trial request", %{}),
      body:
        localize.("%{nickname} asks to try %{class} (%{when}).", %{
          nickname: payload["person_nickname"],
          class: payload["class_name"],
          when: payload["class_when"] || payload["class_starts_at"]
        }),
      url: payload["url"] || "/admin/trials"
    }
  end

  def build("trial_booked", payload, localize) do
    %{
      title: localize.("New trial", %{}),
      body:
        localize.("%{nickname} booked a trial in %{class} (%{when}).", %{
          nickname: payload["person_nickname"],
          class: payload["class_name"],
          when: payload["class_when"] || payload["class_starts_at"]
        }),
      url: payload["url"] || "/admin/trials"
    }
  end

  def build("trial_cancelled", payload, localize) do
    %{
      title: localize.("Trial cancelled", %{}),
      body:
        localize.("%{nickname} cancelled their trial in %{class}.", %{
          nickname: payload["person_nickname"],
          class: payload["class_name"]
        }),
      url: payload["url"] || "/admin/trials"
    }
  end

  def build("trial_accepted", payload, localize) do
    %{
      title: localize.("Your trial is booked", %{}),
      body:
        localize.("%{box}: %{class} (%{when}).", %{
          box: payload["box_name"],
          class: payload["class_name"],
          when: payload["class_when"] || payload["class_starts_at"]
        }),
      url: payload["url"] || "/"
    }
  end

  def build("trial_declined", payload, localize) do
    %{
      title: localize.("Trial not accepted", %{}),
      body:
        localize.("%{box} couldn't take you in %{class}.", %{
          box: payload["box_name"],
          class: payload["class_name"]
        }),
      url: payload["url"] || "/"
    }
  end

  def build("trial_reminder", payload, localize) do
    %{
      title: localize.("Your trial is soon", %{}),
      body:
        localize.("%{class} at %{box} (%{when}).", %{
          box: payload["box_name"],
          class: payload["class_name"],
          when: payload["class_when"] || payload["class_starts_at"]
        }),
      url: payload["url"] || "/"
    }
  end

  def build("trial_follow_up", payload, localize) do
    %{
      title: localize.("How was your trial?", %{}),
      body:
        localize.("Want to keep training at %{box}? Send them a message.", %{
          box: payload["box_name"]
        }),
      url: payload["url"] || "/"
    }
  end

  def build("trial_class_cancelled", payload, localize) do
    %{
      title: localize.("Trial class cancelled", %{}),
      body:
        localize.("%{box} cancelled %{class} (%{when}). Pick another class.", %{
          box: payload["box_name"],
          class: payload["class_name"],
          when: payload["class_when"] || payload["class_starts_at"]
        }),
      url: payload["url"] || "/"
    }
  end

  # ADR-143: member groups, open clubs and reports.
  def build("community_group_proposed", payload, localize) do
    %{
      title: localize.("New group to review", %{}),
      body:
        localize.("%{nickname} wants to start «%{group}».", %{
          nickname: payload["person_nickname"],
          group: payload["group_name"]
        }),
      url: payload["url"] || "/admin/community"
    }
  end

  def build("community_group_approved", payload, localize) do
    %{
      title: localize.("Your group is live", %{}),
      body: localize.("«%{group}» is open. Invite people in.", %{group: payload["group_name"]}),
      url: payload["url"] || "/"
    }
  end

  def build("community_group_declined", payload, localize) do
    %{
      title: localize.("Group not approved", %{}),
      body: localize.("The box didn't approve «%{group}».", %{group: payload["group_name"]}),
      url: payload["url"] || "/"
    }
  end

  def build("community_group_join_requested", payload, localize) do
    %{
      title: localize.("Request to join", %{}),
      body:
        localize.("%{nickname} asks to join «%{group}».", %{
          nickname: payload["person_nickname"],
          group: payload["group_name"]
        }),
      url: payload["url"] || "/"
    }
  end

  def build("community_group_join_approved", payload, localize) do
    %{
      title: localize.("You're in", %{}),
      body: localize.("You joined «%{group}».", %{group: payload["group_name"]}),
      url: payload["url"] || "/"
    }
  end

  def build("community_group_archive_warning", payload, localize) do
    %{
      title: localize.("Your group is quiet", %{}),
      body:
        localize.(
          "Nobody has posted in «%{group}» for a while. Post something or it will be archived.",
          %{
            group: payload["group_name"]
          }
        ),
      url: payload["url"] || "/"
    }
  end

  def build("community_report_created", payload, localize) do
    %{
      title: localize.("New report", %{}),
      body: localize.("Someone reported something in the club.", %{}),
      url: payload["url"] || "/admin/community?tab=reports"
    }
  end

  def build("community_club_join_requested", payload, localize) do
    %{
      title: localize.("Request to join", %{}),
      body:
        localize.("%{nickname} asks to join «%{group}».", %{
          nickname: payload["person_nickname"],
          group: payload["club_name"]
        }),
      url: payload["url"] || "/admin/community?tab=clubs"
    }
  end

  def build("community_club_join_approved", payload, localize) do
    %{
      title: localize.("You're in", %{}),
      body: localize.("You joined «%{group}».", %{group: payload["club_name"]}),
      url: payload["url"] || "/"
    }
  end

  # ADR-168: PT squads.
  def build("community_squad_invited", payload, localize) do
    %{
      title: localize.("PT squad invitation", %{}),
      body:
        localize.("%{nickname} invited you to the PT squad «%{group}».", %{
          nickname: payload["person_nickname"],
          group: payload["group_name"]
        }),
      url: payload["url"] || "/"
    }
  end

  # ADR-153: club events.
  def build("community_event_waitlist_promoted", payload, localize) do
    %{
      title: localize.("A place opened up", %{}),
      body: localize.("You're going to «%{event}» (%{when}).", event_bindings(payload)),
      url: payload["url"] || "/"
    }
  end

  def build("community_event_cancelled", payload, localize) do
    body =
      case payload["reason"] do
        reason when is_binary(reason) and reason != "" ->
          localize.(
            "«%{event}» (%{when}) was cancelled: %{reason}",
            Map.put(event_bindings(payload), :reason, reason)
          )

        _none ->
          localize.("«%{event}» (%{when}) was cancelled.", event_bindings(payload))
      end

    %{title: localize.("Event cancelled", %{}), body: body, url: payload["url"] || "/"}
  end

  def build("community_event_changed", payload, localize) do
    changes = String.split(payload["changes"] || "", ",", trim: true)

    body =
      cond do
        "time" in changes and "place" in changes ->
          localize.("«%{event}» has a new time and place: %{when}.", event_bindings(payload))

        "place" in changes ->
          localize.("«%{event}» has a new place.", event_bindings(payload))

        true ->
          localize.("«%{event}» moved to %{when}.", event_bindings(payload))
      end

    %{title: localize.("Event changed", %{}), body: body, url: payload["url"] || "/"}
  end

  def build("community_event_reminder", payload, localize) do
    %{
      title: localize.("Starting soon", %{}),
      body: localize.("«%{event}» starts in two hours (%{when}).", event_bindings(payload)),
      url: payload["url"] || "/"
    }
  end

  def build("community_event_guest_joined", payload, localize) do
    %{
      title: localize.("Your guest is coming", %{}),
      body:
        localize.(
          "%{nickname} is coming to «%{event}» with your guest pass.",
          Map.put(event_bindings(payload), :nickname, payload["person_nickname"])
        ),
      url: payload["url"] || "/"
    }
  end

  def build("community_event_trial_offer", payload, localize) do
    %{
      title: localize.("Try a class", %{}),
      body:
        localize.(
          "Liked «%{event}»? %{box} invites you to a trial class.",
          Map.put(event_bindings(payload), :box, payload["box_name"])
        ),
      url: payload["url"] || "/"
    }
  end

  # ADR-185: co-hosting. The invited box's staff hear the request; the
  # person who asked hears the answer.
  def build("community_event_cohost_request", payload, localize) do
    %{
      title: localize.("Co-host request", %{}),
      body:
        localize.(
          "%{box} invites you to co-host «%{event}» (%{when}).",
          Map.put(event_bindings(payload), :box, payload["box_name"])
        ),
      url: payload["url"] || "/"
    }
  end

  def build("community_event_cohost_answered", payload, localize) do
    bindings = Map.put(event_bindings(payload), :box, payload["box_name"])

    body =
      case payload["answer"] do
        "accepted" -> localize.("%{box} will co-host «%{event}».", bindings)
        "declined" -> localize.("%{box} declined to co-host «%{event}».", bindings)
        _removed -> localize.("%{box} no longer co-hosts «%{event}».", bindings)
      end

    %{title: localize.("Co-hosting", %{}), body: body, url: payload["url"] || "/"}
  end

  def build("community_event_message", payload, localize) do
    %{
      title: localize.("Message about «%{event}»", event_bindings(payload)),
      body: payload["message"] || "",
      url: payload["url"] || "/"
    }
  end

  # ADR-156: invites.
  def build("referral_progress", payload, localize) do
    bindings = %{nickname: payload["person_nickname"]}

    body =
      case payload["stage"] do
        "event" ->
          localize.("%{nickname} came to the event you invited them to.", bindings)

        "trial" ->
          localize.("%{nickname} came to a trial.", bindings)

        "joined" ->
          localize.("%{nickname} joined the box.", bindings)

        "paid" ->
          localize.("%{nickname} subscribed.", bindings)

        _signed_up ->
          localize.("%{nickname} signed up with your invite.", bindings)
      end

    %{
      title: localize.("Your invite", %{}),
      body: body,
      url: payload["url"] || "/me/referrals?tab=invites"
    }
  end

  def build("referral_reward", payload, localize) do
    body =
      case payload["reward_status"] do
        "given" -> localize.("Your referral reward was given.", %{})
        "rejected" -> localize.("Your referral was not approved.", %{})
        _approved -> localize.("Your referral reward was approved.", %{})
      end

    %{
      title: localize.("Referral reward", %{}),
      body: body,
      url: payload["url"] || "/me/referrals?tab=invites"
    }
  end

  def build("referral_review", payload, localize) do
    %{
      title: localize.("Referral to approve", %{}),
      body:
        localize.("%{nickname} subscribed, invited by %{referrer}.", %{
          nickname: payload["person_nickname"],
          referrer: payload["referrer_nickname"]
        }),
      url: payload["url"] || "/admin/marketing/referrals"
    }
  end

  def build("around_new_matches", payload, localize) do
    %{
      title: localize.("New near you", %{}),
      body:
        localize.("New for «%{name}»: %{count}", %{
          name: payload["filter_name"],
          count: payload["count"]
        }),
      url: payload["url"] || "/around"
    }
  end

  # ADR-400 follow-up: calm, grouped; the count is in the bell (ICU plural on the web).
  def build("rank_skills_checked", payload, localize) do
    %{
      title: localize.("New skills", %{}),
      body: localize.("Your coach ticked new skills for %{rank}.", %{rank: payload["rank_name"]}),
      url: payload["url"] || "/box/ranks"
    }
  end

  # ADR-158: neutral wording, no numbers.
  def build("body_measure_reminder", payload, localize) do
    %{
      title: localize.("Time for a new measurement", %{}),
      body: localize.("A new snapshot helps you see your trend. It takes a minute.", %{}),
      url: payload["url"] || "/journal"
    }
  end

  # ADR-160: Buddy για στήριξη. Calm words; the message the member typed
  # shows in the app, a craving's details never travel.
  def build("buddy_invite", payload, localize) do
    %{
      title: localize.("A check-in buddy invitation", %{}),
      body:
        localize.("%{nickname} asks you to be their check-in buddy.", %{
          nickname: payload["nickname"] || ""
        }),
      url: payload["url"] || "/me/buddies"
    }
  end

  def build("buddy_accepted", payload, localize) do
    %{
      title: localize.("You have a check-in buddy", %{}),
      body:
        localize.("%{nickname} accepted. They hear from you only when you ask.", %{
          nickname: payload["nickname"] || ""
        }),
      url: payload["url"] || "/me/buddies"
    }
  end

  def build("support_request", payload, localize) do
    %{
      title:
        localize.("%{nickname} is having a hard moment", %{nickname: payload["nickname"] || ""}),
      body: localize.("I'm here · Shall we go for a walk? · Call me", %{}),
      url: payload["url"] || "/me/buddies"
    }
  end

  def build("support_reply", payload, localize) do
    bindings = %{nickname: payload["nickname"] || ""}

    body =
      case payload["kind"] do
        "walk" -> localize.("%{nickname}: Shall we go for a walk?", bindings)
        "call" -> localize.("%{nickname}: Call me", bindings)
        "text" -> payload["text"] || localize.("%{nickname}: I'm here", bindings)
        _here -> localize.("%{nickname}: I'm here", bindings)
      end

    %{
      title: localize.("%{nickname} replied", bindings),
      body: body,
      url: payload["url"] || "/me/buddies"
    }
  end

  # ADR-167: seasons.
  def build("season_requested", payload, localize) do
    key =
      if payload["enrollment_status"] == "waitlisted",
        do: "%{nickname} joined the waitlist of %{season}.",
        else: "%{nickname} asks for a place in %{season}."

    %{
      title: localize.("Season request", %{}),
      body:
        localize.(key, %{nickname: payload["person_nickname"], season: payload["season_title"]}),
      url: payload["url"] || "/admin/finance?tab=seasons"
    }
  end

  def build("season_confirmed", payload, localize) do
    %{
      title: localize.("Your place is confirmed", %{}),
      body:
        localize.("%{season} starts on %{date}. The programme is in your Box.", %{
          season: payload["season_title"],
          date: payload["starts_on"]
        }),
      url: payload["url"] || "/box"
    }
  end

  def build("season_declined", payload, localize) do
    body = localize.("%{box} could not confirm your place in %{season}.", season_values(payload))

    %{
      title: localize.("Season request not confirmed", %{}),
      body: append_note(body, payload["reason"]),
      url: payload["url"] || "/box"
    }
  end

  def build("season_cancelled", payload, localize) do
    %{
      title: localize.("Season cancelled", %{}),
      body: localize.("%{box} cancelled %{season}.", season_values(payload)),
      url: payload["url"] || "/box"
    }
  end

  def build("support_no_reply_nudge", payload, localize) do
    %{
      title: localize.("No one has replied yet", %{}),
      body:
        localize.(
          "Until then, something small: two minutes of breathing, a glass of water, a short walk.",
          %{}
        ),
      url: payload["url"] || "/journal/wellbeing"
    }
  end

  def build("buddy_weekly_summary", payload, localize) do
    bindings = %{
      nickname: payload["nickname"] || "",
      moments: payload["hard_moments"] || 0,
      overcome: payload["overcome"] || 0,
      requests: payload["support_requests"] || 0
    }

    %{
      title: localize.("%{nickname}'s week", bindings),
      body:
        localize.(
          "%{moments} hard moments, %{overcome} overcome, %{requests} requests for support.",
          bindings
        ),
      url: payload["url"] || "/me/buddies"
    }
  end

  # ADR-160 §2: who wrote, never what (lock-screen safe).
  def build("buddy_message", payload, localize) do
    %{
      title: localize.("Check-in buddy message", %{}),
      body: localize.("%{nickname} sent you a message.", %{nickname: payload["nickname"] || ""}),
      url: payload["url"] || "/me/buddies"
    }
  end

  # ADR-169: framed as a training partner, never a date.
  def build("partner_match", payload, localize) do
    %{
      title: localize.("You found a training partner", %{}),
      body:
        localize.("You and %{nickname} both want to train together. Say hi.", %{
          nickname: payload["nickname"] || ""
        }),
      url: payload["url"] || "/messages?filter=partners"
    }
  end

  def build("partner_message", payload, localize) do
    %{
      title: localize.("Training partner message", %{}),
      body: localize.("%{nickname} sent you a message.", %{nickname: payload["nickname"] || ""}),
      url: payload["url"] || "/messages?filter=partners"
    }
  end

  # ADR-280 verification. The pause never names who was suspended.
  def build("partner_vouch_request", payload, localize) do
    nickname = payload["nickname"] || ""

    %{
      title: localize.("Vouch for %{nickname}?", %{nickname: nickname}),
      body:
        localize.("%{nickname} asks you to vouch for them for Training partners.", %{
          nickname: nickname
        }),
      url: payload["url"] || "/partners/vouch-requests"
    }
  end

  def build("partner_vouched", payload, localize) do
    nickname = payload["nickname"] || ""

    %{
      title: localize.("%{nickname} vouched for you", %{nickname: nickname}),
      body: localize.("One step closer to Training partners.", %{}),
      url: payload["url"] || "/partners/verify"
    }
  end

  def build("partner_verification_decided", %{"outcome" => "approved"} = payload, localize) do
    %{
      title: localize.("You are verified", %{}),
      body: localize.("You can now use Training partners.", %{}),
      url: payload["url"] || "/partners"
    }
  end

  def build("partner_verification_decided", %{"outcome" => "expired"} = payload, localize) do
    %{
      title: localize.("Take a new selfie", %{}),
      body:
        localize.(
          "Your selfie was deleted after 7 days without a check. Take a new one to finish.",
          %{}
        ),
      url: payload["url"] || "/partners/verify"
    }
  end

  def build("partner_verification_decided", payload, localize) do
    %{
      title: localize.("Verification not approved", %{}),
      body: localize.("The Palee team could not verify your account. You can try again.", %{}),
      url: payload["url"] || "/partners/verify"
    }
  end

  def build("partner_sponsor_penalty", payload, localize) do
    %{
      title: localize.("Someone you vouched for was suspended", %{}),
      body:
        localize.("You can vouch again from %{date}. Your own access stays.", %{
          date: payload["until"] || ""
        }),
      url: payload["url"] || "/partners/vouch-requests"
    }
  end

  # ADR-160 §4: counts only, never craving times.
  def build("coach_wellness_summary", payload, localize) do
    bindings = %{
      nickname: payload["client_nickname"] || "",
      sleep: payload["sleep_nights"] || 0,
      water: payload["water_days"] || 0,
      meals: payload["meal_days"] || 0
    }

    %{
      title: localize.("%{nickname}: weekly wellness", bindings),
      body:
        localize.(
          "%{sleep} nights at the sleep goal, %{water} days on water, %{meals} days with meals logged.",
          bindings
        ),
      url: payload["url"] || "/admin/users"
    }
  end

  # ADR-159: lock-screen safe, so neither push names a craving or a number.
  def build("craving_follow_up", payload, localize) do
    %{
      title: localize.("How did it go?", %{}),
      body: localize.("A quick note on earlier helps you see what works for you.", %{}),
      url: payload["url"] || "/journal/wellbeing"
    }
  end

  # ADR-1000: «Υπενθυμίσεις Journal». The policy picked the template; a
  # friend's name only ever names someone the person follows. Never guilt.
  def build("journal_nudge", payload, localize) do
    names = List.wrap(payload["names"])
    values = %{name: Enum.at(names, 0) || "", other: Enum.at(names, 1) || ""}
    {title, body} = journal_nudge_texts(payload["template"], localize, values)

    %{title: title, body: body, url: payload["url"] || "/journal"}
  end

  # ADR-1000: Sunday evening's «Η εβδομάδα σου», shareable in one tap.
  def build("journal_weekly_recap", payload, localize) do
    values = %{
      entries: to_string(payload["entries"] || 0),
      workouts: to_string(payload["workouts"] || 0),
      streak: to_string(payload["streak"] || 0)
    }

    body =
      if payload["streak"] in [nil, 0, "0"],
        do:
          localize.(
            "Journal: %{entries} · Workouts: %{workouts}. Share your week in one tap.",
            values
          ),
        else:
          localize.(
            "Journal: %{entries} · Workouts: %{workouts} · Streak: %{streak} 🔥 Share your week in one tap.",
            values
          )

    %{title: localize.("Your week 📓", %{}), body: body, url: payload["url"] || "/journal"}
  end

  # ADR-1000: nobody's first post goes unanswered.
  def build("community_first_post", payload, localize) do
    %{
      title: localize.("First post from %{name} 👋", %{name: payload["person_nickname"] || ""}),
      body: localize.("Say hi and make them feel welcome.", %{}),
      url: payload["url"] || "/"
    }
  end

  # ADR-1040: who tagged the person (or their box), and where; the excerpt
  # only where the text may travel (never a staff note).
  def build("mentioned", payload, localize) do
    name = payload["person_nickname"] || ""

    title =
      case payload["box_name"] do
        box when is_binary(box) and box != "" ->
          localize.("%{name} mentioned %{box}", %{name: name, box: box})

        _person ->
          localize.("%{name} mentioned you", %{name: name})
      end

    %{
      title: title,
      body: mention_body(payload, localize),
      url: payload["url"] || "/"
    }
  end

  # ADR-162: the export holds the whole journal, so the push says nothing more.
  def build("journal_export_ready", payload, localize) do
    %{
      title: localize.("Your journal export is ready", %{}),
      body: localize.("Download it within seven days from Settings.", %{}),
      url: payload["url"] || "/me/settings#journal-export"
    }
  end

  # ADR-161: names the provider, never what failed.
  def build("device_sync_error", payload, localize) do
    %{
      title: localize.("Garmin stopped syncing", %{}),
      body:
        localize.("Reconnect it from Connected devices to bring your workouts in again.", %{}),
      url: payload["url"] || "/me/devices"
    }
  end

  def build("water_reminder", payload, localize) do
    %{
      title: localize.("A glass of water?", %{}),
      body: localize.("The afternoon is a good moment to catch up on water.", %{}),
      url: payload["url"] || "/journal/wellbeing"
    }
  end

  # ADR-393: a WOD the person already performed was edited.
  def build("logged_workout_changed", payload, localize) do
    body =
      case payload["workout_title"] do
        title when is_binary(title) and title != "" ->
          localize.("%{title} changed after you did it. See it as it was in your Journal.", %{
            title: title
          })

        _untitled ->
          localize.("A WOD you did changed. See it as it was in your Journal.", %{})
      end

    %{
      title: localize.("The WOD changed", %{}),
      body: body,
      url: payload["url"] || "/journal"
    }
  end

  # ADR-388: a request from the box's website reached «Ενδιαφερόμενοι».
  def build("site_request", payload, localize) do
    bindings = %{name: payload["person_name"] || "-"}

    %{
      title:
        if(payload["kind"] == "contact",
          do: localize.("Question from the website", %{}),
          else: localize.("Trial request from the website", %{})
        ),
      body: localize.("%{name} wrote through the box's website. Answer or call them.", bindings),
      url: payload["url"] || "/admin/leads"
    }
  end

  # ADR-397: the Palee team decided on a review the person reported.
  def build("box_review_report_decided", payload, localize) do
    body =
      case payload["outcome"] do
        "hide" ->
          localize.("The Palee team hid the review you reported.", %{})

        "remove" ->
          localize.("The Palee team removed the review you reported.", %{})

        _keep ->
          localize.("The Palee team checked the review you reported and kept it.", %{})
      end

    %{
      title: localize.("Your report was decided", %{}),
      body: body,
      url: payload["url"] || "/box"
    }
  end

  # ADR-397: the Palee team hid, removed or restored the person's review.
  def build("box_review_moderated", %{"outcome" => "restore"} = payload, localize) do
    %{
      title: localize.("The Palee team restored your review", %{}),
      body: localize.("Your review shows again in the box's reviews.", %{}),
      url: payload["url"] || "/box"
    }
  end

  def build("box_review_moderated", payload, localize) do
    title =
      if payload["outcome"] == "remove",
        do: localize.("The Palee team removed your review", %{}),
        else: localize.("The Palee team hid your review", %{})

    %{
      title: title,
      body: localize.("See why and what you can do.", %{}),
      url: payload["url"] || "/box"
    }
  end

  # ADR-530: the migration moved the box's website to «Αρένα».
  def build("site_template_changed", payload, localize) do
    %{
      title: localize.("Your website has a new look", %{}),
      body:
        localize.(
          "It now uses the Arena template. See it, pick another one or publish it as it is.",
          %{}
        ),
      url: payload["url"] || "/admin/settings/website"
    }
  end

  # ADR-552.
  def build("join_requested", payload, localize) do
    %{
      title: localize.("Asks to join the box", %{}),
      body:
        localize.("%{nickname} asks to become a box member.", %{
          nickname: payload["person_nickname"]
        }),
      url: payload["url"] || "/admin/users"
    }
  end

  # ADR-871: the relation with the box, in the provider's words (a box or an
  # independent coach).
  def build("box_relation_changed", payload, localize) do
    box = payload["box_name"]
    relation = relation_label(payload["relation"], payload["provider_kind"], localize)
    what = relation_meaning(payload["relation"], payload["provider_kind"], localize)

    body =
      case {payload["reason"], payload["package_names"]} do
        {"packages", [_ | _] = names} ->
          localize.(
            "Now that %{packages} is active, you are «%{relation}» at %{box}: %{what}.",
            %{
              packages: Enum.join(names, " + "),
              relation: relation,
              box: box,
              what: what
            }
          )

        {"accepted", _names} ->
          localize.("%{box} accepted your request: you are «%{relation}» now, %{what}.", %{
            box: box,
            relation: relation,
            what: what
          })

        _other ->
          localize.("From today you are «%{relation}» at %{box}: %{what}.", %{
            relation: relation,
            box: box,
            what: what
          })
      end

    %{
      title: localize.("Your relation with %{box}", %{box: box}),
      body: body,
      url: payload["url"] || "/box"
    }
  end

  def build("box_relation_requested", payload, localize) do
    %{
      title: localize.("A relation change to answer", %{}),
      body:
        localize.("%{nickname} asks to become «%{relation}».", %{
          nickname: payload["person_nickname"],
          relation: relation_label(payload["to_relation"], "gym", localize)
        }),
      url: payload["url"] || "/admin/users"
    }
  end

  def build("box_relation_request_declined", payload, localize) do
    %{
      title: localize.("Your request for another relation", %{}),
      body:
        localize.("%{box} did not accept «%{relation}». You can write to the box.", %{
          box: payload["box_name"],
          relation: relation_label(payload["to_relation"], "gym", localize)
        }),
      url: payload["url"] || "/me/clubs"
    }
  end

  # ADR-580: the box's own words when it wrote some.
  def build("follower_invited", payload, localize) do
    %{
      title: localize.("%{box} invites you to become a member", %{box: payload["box_name"]}),
      body:
        case payload["message"] do
          message when is_binary(message) and message != "" -> String.slice(message, 0, 140)
          _none -> localize.("See the box's packages and join in a few taps.", %{})
        end,
      url: payload["url"] || "/"
    }
  end

  def build("join_request_accepted", payload, localize) do
    %{
      title: localize.("You are a box member", %{}),
      body: localize.("%{box} accepted you as a box member.", %{box: payload["box_name"]}),
      url: payload["url"] || "/box"
    }
  end

  # ADR-595.
  def build("box_membership_ended", payload, localize) do
    box = payload["box_name"]

    %{
      title: localize.("Your box membership ended", %{}),
      body:
        case payload["access_until"] do
          until when is_binary(until) and until != "" ->
            localize.(
              "%{box} ended your box membership. Your package stays usable until %{date}.",
              %{
                box: box,
                date: until
              }
            )

          _none ->
            localize.("%{box} ended your box membership.", %{box: box})
        end,
      url: payload["url"] || "/me/payments"
    }
  end

  def build("join_request_declined", payload, localize) do
    %{
      title: localize.("Your request to join", %{}),
      body:
        localize.("%{box} did not accept your request. You can write to the box.", %{
          box: payload["box_name"]
        }),
      url: payload["url"] || "/"
    }
  end

  # ADR-633: «Το θέλω» to pay at the desk; the queue holds «Ενεργοποίηση»
  # and «Απόρριψη».
  # ADR-681: a free package has nothing to pay.
  def build("package_requested", payload, localize) do
    names = %{nickname: payload["person_nickname"], package: payload["package_name"]}

    %{
      title: localize.("A package to activate", %{}),
      body:
        if(payload["free"] == true,
          do: localize.("%{nickname} wants the free package %{package}.", names),
          else: localize.("%{nickname} wants %{package} and will pay at the front desk.", names)
        ),
      url: payload["url"] || "/admin/finance"
    }
  end

  def build("package_rule_started", payload, localize) do
    %{
      title: localize.("Booking now needs a package", %{}),
      body:
        localize.(
          "%{count} members train without a package. They keep booking until %{date}; see the list.",
          %{count: payload["count"], date: payload["ends_on"]}
        ),
      url: payload["url"] || "/admin/finance"
    }
  end

  def build("package_request_declined", payload, localize) do
    %{
      title: localize.("Your package request was declined", %{}),
      body:
        localize.("%{box} declined %{package}: %{reason}", %{
          box: payload["box_name"],
          package: payload["package_name"],
          reason: payload["reason"]
        }),
      url: payload["url"] || "/me/payments"
    }
  end

  # ADR-681.
  def build("package_request_activated", payload, localize) do
    %{
      title: localize.("Your package has started", %{}),
      body:
        localize.("%{box} activated %{package}. You can book classes.", %{
          box: payload["box_name"],
          package: payload["package_name"]
        }),
      url: payload["url"] || "/me/payments"
    }
  end

  # ADR-746.
  def build("box_screen_taken", payload, localize) do
    %{
      title: localize.("%{screen} shows another class", %{screen: payload["screen_name"]}),
      body:
        localize.("%{coach} took the screen. You can take it back from your class's timer.", %{
          coach: payload["taken_by"] || ""
        }),
      url: payload["url"] || "/admin/schedule"
    }
  end

  # ADR-690.
  def build("workout_kind_adopted", payload, localize) do
    %{
      title: localize.("Palee reviewed your workout type", %{}),
      body:
        localize.(
          "«%{label}» now follows the Palee list, and your box's WODs moved with it.",
          %{label: payload["label"]}
        ),
      url: payload["url"] || "/admin/settings"
    }
  end

  # ADR-660.
  def build("package_removed", payload, localize) do
    cancelled = payload["cancelled_bookings"] || 0
    replacement = payload["replacement_package_name"]
    changed? = is_binary(replacement) and replacement != ""

    lines =
      [
        if(changed?,
          do:
            localize.("%{box} changed your package from %{package} to %{replacement}.", %{
              box: payload["box_name"],
              package: payload["package_name"],
              replacement: replacement
            }),
          else:
            localize.("%{box} removed your package %{package}.", %{
              box: payload["box_name"],
              package: payload["package_name"]
            })
        ),
        if(cancelled > 0,
          do: localize.("Your upcoming bookings were cancelled: %{count}.", %{count: cancelled})
        ),
        case payload["reason"] do
          reason when is_binary(reason) and reason != "" ->
            localize.("Reason: %{reason}", %{reason: reason})

          _none ->
            nil
        end
      ]
      |> Enum.reject(&is_nil/1)

    %{
      title:
        if(changed?,
          do: localize.("Your package was changed", %{}),
          else: localize.("Your package was removed", %{})
        ),
      body: Enum.join(lines, " "),
      url: payload["url"] || "/me/payments"
    }
  end

  # ADR-770.
  def build("package_terms_changed", payload, localize) do
    bindings = %{
      box: payload["box_name"],
      package: payload["package_name"],
      date: day_month_year(payload["next_on"])
    }

    now? = (payload["now_count"] || 0) not in [0, "0"]
    next? = is_binary(payload["next_on"]) and payload["next_on"] != ""

    body =
      cond do
        now? and next? ->
          localize.(
            "%{box} · %{package}: some changes apply from today, the rest from %{date}.",
            bindings
          )

        next? ->
          localize.("%{box} · %{package}: new terms from %{date}.", bindings)

        true ->
          localize.("%{box} · %{package}: new terms apply from today.", bindings)
      end

    %{
      title: localize.("Your subscription package is changing", %{}),
      body: body,
      url: payload["url"] || "/me/payments"
    }
  end

  # ADR-795.
  def build("package_start_review", payload, localize) do
    bindings = %{box: payload["box_name"], package: payload["package_name"]}

    title =
      case payload["severity"] do
        "important" -> localize.("Your package costs more now", %{})
        "serious" -> localize.("Your package gives less now", %{})
        _warning -> localize.("Your package changed", %{})
      end

    %{
      title: title,
      body:
        localize.(
          "%{box} · %{package} changed while it waited. See what changed to start it.",
          bindings
        ),
      url: payload["url"] || "/me/payments"
    }
  end

  def build("package_rule_grace", payload, localize) do
    %{
      title: localize.("Choose a package", %{}),
      body:
        localize.(
          "%{box} now takes bookings with a package. You can keep booking until %{date}.",
          %{box: payload["box_name"], date: payload["ends_on"]}
        ),
      url: payload["url"] || "/me/payments"
    }
  end

  # ADR-220.
  def build("member_leaving", payload, localize) do
    bindings = %{nickname: payload["person_nickname"], date: payload["leaving_on"]}

    %{
      title: localize.("A box member is leaving", %{}),
      body: localize.("%{nickname} is leaving the box. Last day: %{date}.", bindings),
      url: payload["url"] || "/admin/users"
    }
  end

  # ADR-155 (board 10, Q3).
  def build("check_in_visitor", payload, localize) do
    bindings = %{
      nickname: payload["person_nickname"],
      box: payload["box_name"],
      when: payload["scanned_when"] || payload["scanned_at"]
    }

    body =
      if payload["trial_available"] in [true, "true"],
        do:
          localize.(
            "%{nickname} scanned the door at %{box} (%{when}) - not a member yet. Trials are open.",
            bindings
          ),
        else:
          localize.(
            "%{nickname} scanned the door at %{box} (%{when}) - not a member yet.",
            bindings
          )

    %{
      title: localize.("Visitor at the door", %{}),
      body: body,
      url: payload["url"] || "/admin/check-in"
    }
  end

  def build("challenge_completed", payload, localize) do
    %{
      title: localize.("Challenge completed", %{}),
      body:
        payload["badge_label"] || payload["title"] || localize.("You completed a challenge.", %{}),
      url: payload["url"] || "/#challenges"
    }
  end

  def build("invoice_issued", payload, localize) do
    invoice_number = payload["invoice_number"] || localize.("invoice", %{})

    %{
      title: localize.("New invoice", %{}),
      body:
        payload["body"] ||
          localize.("Invoice %{invoice_number} has been issued for your account.", %{
            invoice_number: invoice_number
          }),
      url: payload["url"] || "/me/payments"
    }
  end

  def build("payment_reminder", payload, localize) do
    cents = payload["outstanding_balance_cents"] || 0
    amount = "€" <> :erlang.float_to_binary(cents / 100, decimals: 2)

    %{
      title: localize.("Payment reminder", %{}),
      body:
        payload["body"] ||
          localize.("You have an outstanding balance of %{amount} due.", %{amount: amount}),
      url: payload["url"] || "/me/payments"
    }
  end

  def build("booking_waitlist_promoted", payload, localize) do
    %{
      title: localize.("You got a spot", %{}),
      body:
        localize.(
          "A place opened up in %{class}. Your booking is confirmed or awaiting approval.",
          %{
            class: payload["class_name"] || ""
          }
        ),
      url: payload["url"] || "/box/schedule"
    }
  end

  # ADR-790: staff put the member on a full class's waitlist.
  def build("booking_waitlisted_by_staff", payload, localize) do
    values = %{
      class: payload["class_name"] || "",
      time: payload["class_when"] || payload["class_starts_at"] || ""
    }

    body =
      case payload["position"] do
        position when is_integer(position) ->
          localize.(
            "The box put you on the waitlist for %{class} (%{time}). You are number %{position} in line; if a place opens, you are booked automatically.",
            Map.put(values, :position, position)
          )

        _unknown ->
          localize.(
            "The box put you on the waitlist for %{class} (%{time}). If a place opens, you are booked automatically.",
            values
          )
      end

    %{
      title: localize.("You are on the waitlist", %{}),
      body: body,
      url: payload["url"] || "/box/schedule"
    }
  end

  # ADR-904: staff cancelled the member's seat, never charged.
  def build("booking_cancelled_by_staff", payload, localize) do
    values = %{
      class: payload["class_name"] || "",
      time: payload["class_when"] || payload["class_starts_at"] || ""
    }

    {title, body} =
      if payload["waitlisted"] == true,
        do:
          {localize.("You are off the waitlist", %{}),
           localize.("The box took you off the waitlist for %{class} (%{time}).", values)},
        else:
          {localize.("Your booking was cancelled", %{}),
           localize.(
             "The box cancelled your booking for %{class} (%{time}). It is not charged.",
             values
           )}

    %{title: title, body: body, url: payload["url"] || "/box/schedule"}
  end

  # ADR-252: neutral wording; the document's title, never its text.
  def build("document_signature_requested", payload, localize) do
    %{
      title: localize.("A document to sign", %{}),
      body:
        localize.("%{business} asks you to read and sign «%{title}».", %{
          business: payload["business_name"] || "",
          title: payload["title"] || ""
        }),
      url: payload["url"] || "/me/documents"
    }
  end

  # ADR-252: only the date, never anything about the person's health.
  def build("health_certificate_expiring", payload, localize) do
    %{
      title: localize.("Your health certificate expires soon", %{}),
      body:
        localize.("Upload a new health certificate before %{date}.", %{
          date: payload["expires_on"] || ""
        }),
      url: payload["url"] || "/me/documents"
    }
  end

  def build("package_expiring", payload, localize) do
    %{
      title: localize.("Your package ends soon", %{}),
      body:
        localize.("%{package} ends on %{date}.", %{
          package: payload["package_name"] || "",
          date: payload["ends_on"] || ""
        }),
      url: payload["url"] || "/me/payments"
    }
  end

  def build("subscription_expiring", payload, localize) do
    params = %{
      package: payload["package_name"] || localize.("your subscription", %{}),
      date: payload["ends_on"] || "",
      days: payload["days_left"] || 0
    }

    # ADR-500: the box may also remind on the day it ends (days_left 0).
    if params.days == 0 do
      %{
        title: localize.("Your subscription ends today", %{}),
        body:
          payload["body"] ||
            localize.("%{package} ends today. Renew to keep booking classes.", params),
        url: payload["url"] || "/me/payments"
      }
    else
      %{
        title: localize.("Your subscription ends soon", %{}),
        body:
          payload["body"] ||
            localize.(
              "%{package} ends on %{date} (in %{days} days). Renew to keep booking classes.",
              params
            ),
        url: payload["url"] || "/me/payments"
      }
    end
  end

  def build("form_review_submitted", payload, localize) do
    %{
      title: localize.("New form review request", %{}),
      body:
        localize.("%{client} sent a video for feedback.", %{
          client: payload["client_nickname"] || ""
        }),
      url: payload["url"] || "/admin/coaching?tab=form-reviews"
    }
  end

  def build("form_review_completed", payload, localize) do
    %{
      title: localize.("Your form review is ready", %{}),
      body: localize.("Your coach left feedback on your video.", %{}),
      url: payload["url"] || "/box/coach"
    }
  end

  # ADR-187: a person asked for a password reset.
  def build("password_reset_requested", payload, localize) do
    name = payload["person_name"] || payload["person_handle"] || ""

    %{
      title: localize.("Password reset request", %{}),
      body:
        localize.("%{name} (@%{handle}) can't sign in and asked for a password reset.", %{
          name: name,
          handle: payload["person_handle"] || ""
        }),
      url: payload["url"] || "/password-resets"
    }
  end

  def build("password_reset_completed", payload, localize) do
    %{
      title: localize.("Your password was reset", %{}),
      body:
        localize.(
          "Your password was changed with a reset link or a recovery code, and every device was signed out. If this wasn't you, contact your box or Palee support.",
          %{}
        ),
      url: payload["url"] || "/me/settings#security"
    }
  end

  # ADR-184 follow-up: the one reminder before an idle demo is archived.
  def build("business_demo_idle", payload, localize) do
    %{
      title: localize.("Your demo business is waiting for you", %{}),
      body:
        localize.(
          "Nobody has used %{business} for a while. If nobody opens it in the next %{days} days, its demo data is removed and it is archived. You can reopen it any time.",
          %{business: payload["business_name"] || "", days: payload["days_left"] || ""}
        ),
      url: payload["url"] || "/admin"
    }
  end

  # ADR-212: vendors, before (and after) the SMTP key expires.
  def build("email_key_expiring", payload, localize) do
    values = %{days: payload["days_left"] || "", date: payload["expires_on"] || ""}

    {title, body} =
      case Integer.parse(to_string(payload["days_left"] || "")) do
        {days, ""} when days < 0 ->
          {localize.("The email key has expired", %{}),
           localize.(
             "Palee's SMTP key expired on %{date}, so Palee can't send email. Create a new key in Brevo and update the server's secret.",
             values
           )}

        _expiring ->
          {localize.("The email key expires soon", %{}),
           localize.(
             "Palee's SMTP key expires in %{days} days (%{date}). Create a new key in Brevo and update the server's secret before then, or Palee stops sending email.",
             values
           )}
      end

    %{title: title, body: body, url: payload["url"] || "/platform"}
  end

  # ADR-850 (ANR pick 1C): 5′ before, the motivation first, then the class
  # and the check-in. Each seat keeps one of three openings.
  def build("class_starting_soon", payload, localize) do
    values = %{class: payload["class_name"] || ""}

    title =
      case to_string(payload["opening"]) do
        "1" -> localize.("Today counts 🔥", %{})
        "2" -> localize.("Let's go for a PR!", %{})
        _first -> localize.("Hey pal, 5′ to go 💪", %{})
      end

    %{
      title: title,
      body: localize.("%{class} in 5′.\nAt the box? Check in with one tap.", values),
      url: payload["url"] || "/box",
      actions: [
        %{action: "check_in", title: localize.("Check-in", %{})},
        %{action: "late", title: localize.("Running late", %{})}
      ]
    }
  end

  # ADR-850: 15′ after the end. «Μπράβο που ήρθες» only with a check-in
  # (ANR pick 3); three feelings on the notification (pick 4A). ADR-1050
  # (ANR 2026-12-05): without a check-in it first asks whether the person
  # went at all, «Ναι, πήγα» or «Όχι σήμερα».
  def build("class_how_did_it_go", payload, localize) do
    values = %{class: payload["class_name"] || ""}

    if payload["checked_in"] in [true, "true"] do
      %{
        title: localize.("How did %{class} go?", values),
        body: localize.("Well done for coming 💪 One tap and it goes in your Journal.", %{}),
        url: payload["url"] || "/journal",
        actions: feel_actions(localize)
      }
    else
      %{
        title: localize.("Did you make it to %{class}?", values),
        body: localize.("If you did, one tap and it goes in your Journal.", %{}),
        url: payload["url"] || "/journal",
        actions: went_actions(localize)
      }
    end
  end

  def build("class_member_late", payload, localize) do
    %{
      title: localize.("Running a little late", %{}),
      body:
        localize.("%{name} is running a little late for %{class} (%{when}).", %{
          name: payload["person_nickname"] || "",
          class: payload["class_name"] || "",
          when: payload["class_when"] || ""
        }),
      url: payload["url"] || "/admin/schedule"
    }
  end

  # ADR-176: a class still without its WOD on its day.
  def build("class_workout_missing", payload, localize) do
    values = %{class: payload["class_name"] || "", when: payload["class_when"] || ""}

    body =
      cond do
        payload["published"] in [false, "false"] ->
          localize.(
            "%{class} (%{when}) has no WOD, so box members can't see or book it. Link one to publish it.",
            values
          )

        payload["alert"] == "hour_before" ->
          localize.("%{class} (%{when}) starts in an hour and still has no WOD.", values)

        true ->
          localize.("%{class} (%{when}) has no WOD yet. Link one before it starts.", values)
      end

    %{
      title: localize.("A class has no WOD", %{}),
      body: body,
      url: payload["url"] || "/admin/schedule"
    }
  end

  def build("coaching_reply_overdue", payload, localize) do
    %{
      title: localize.("A client is waiting for a reply", %{}),
      body:
        localize.("%{client} has been waiting longer than the promised reply time.", %{
          client: payload["client_nickname"] || ""
        }),
      url: payload["url"] || "/admin/coaching?tab=replies"
    }
  end

  def build("nutrition_plan_updated", payload, localize) do
    %{
      title: localize.("Your nutrition plan was updated", %{}),
      body: localize.("Open it to see what changed.", %{}),
      url: payload["url"] || "/box/coach"
    }
  end

  def build("training_goal_updated", payload, localize) do
    %{
      title: localize.("Your weekly goal changed", %{}),
      body:
        localize.("%{person} set your goal to %{target} workouts a week. You can change it.", %{
          person: payload["set_by_nickname"] || "",
          target: payload["target"] || ""
        }),
      url: payload["url"] || "/me/settings#training-schedule"
    }
  end

  def build("appointment_booked", payload, localize) do
    %{
      title: localize.("New appointment booked", %{}),
      body:
        localize.("%{client} booked a session for %{time}.", %{
          client: payload["client_nickname"] || "",
          time: payload["starts_when"] || payload["starts_at"] || ""
        }),
      url: payload["url"] || "/admin/appointments"
    }
  end

  def build("class_cancelled", payload, localize) do
    class = payload["class_name"] || ""
    time = payload["class_when"] || payload["class_starts_at"] || ""

    body =
      case payload["reason"] do
        reason when is_binary(reason) and reason != "" ->
          localize.("%{class} (%{time}) was cancelled: %{reason}. Your place was released.", %{
            class: class,
            time: time,
            reason: reason
          })

        _none ->
          localize.("%{class} (%{time}) was cancelled. Your place was released.", %{
            class: class,
            time: time
          })
      end

    %{
      title: localize.("Class cancelled", %{}),
      body: body,
      url: payload["url"] || "/box/schedule"
    }
  end

  # ADR-860: the cancel was undone after the member heard of it.
  def build("class_restored", payload, localize) do
    %{
      title: localize.("Class back on", %{}),
      body:
        localize.("%{class} (%{time}) is on again. Your place is back.", %{
          class: payload["class_name"] || "",
          time: payload["class_when"] || payload["class_starts_at"] || ""
        }),
      url: payload["url"] || "/box/schedule"
    }
  end

  def build("appointment_cancelled", payload, localize) do
    %{
      title: localize.("Appointment cancelled", %{}),
      body:
        localize.("The session on %{time} was cancelled.", %{
          time: payload["starts_when"] || payload["starts_at"] || ""
        }),
      url: payload["url"] || "/box/appointments"
    }
  end

  def build("coach_client_assigned", %{"undone" => true} = payload, localize) do
    %{
      title: localize.("A coach assignment was undone", %{}),
      body:
        localize.("%{coach} is no longer coaching %{client}: the assignment was undone.", %{
          coach: payload["coach_nickname"] || "",
          client: payload["client_nickname"] || ""
        }),
      url: payload["url"] || "/admin/users"
    }
  end

  def build("coach_client_assigned", payload, localize) do
    %{
      title: localize.("A coach took a new athlete", %{}),
      body:
        localize.("%{coach} is now coaching %{client}.", %{
          coach: payload["coach_nickname"] || "",
          client: payload["client_nickname"] || ""
        }),
      url: payload["url"] || "/admin/users"
    }
  end

  def build("inventory_repair_needed", payload, localize) do
    %{
      title: localize.("A machine needs attention", %{}),
      body:
        localize.("%{machine}: %{note}", %{
          machine: payload["machine_name"] || "",
          note: payload["body"] || ""
        }),
      url: payload["url"] || "/admin/inventory"
    }
  end

  def build("cleaning_point_not_cleaned", payload, localize) do
    %{
      title: localize.("A room was not fully cleaned", %{}),
      body:
        localize.("%{space}: %{notes}", %{
          space: payload["space_name"] || "",
          notes: payload["notes"] || ""
        }),
      url: payload["url"] || "/admin/cleaning"
    }
  end

  def build("inventory_stock_low", %{"status" => "reported"} = payload, localize) do
    %{
      title: localize.("Reported running low", %{}),
      body:
        localize.("%{item}: %{note}", %{
          item: payload["supply_name"] || "",
          note: payload["note"] || ""
        }),
      url: payload["url"] || "/admin/inventory"
    }
  end

  def build("inventory_digest", payload, localize) do
    %{
      title: localize.("Inventory today", %{}),
      body:
        localize.("Needs attention: %{items}", %{
          items: Enum.join(List.wrap(payload["highlights"]), ", ")
        }),
      url: payload["url"] || "/admin/inventory"
    }
  end

  def build("inventory_stock_low", payload, localize) do
    %{
      title: localize.("Running low", %{}),
      body:
        localize.("%{item}: %{quantity} left.", %{
          item: payload["supply_name"] || "",
          quantity: payload["quantity"] || ""
        }),
      url: payload["url"] || "/admin/inventory"
    }
  end

  def build("shop_stock_low", payload, localize) do
    item =
      [payload["product_title"], payload["variant_title"]]
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.join(" · ")

    %{
      title: localize.("Shop stock running low", %{}),
      body:
        localize.("%{item}: %{quantity} left.", %{
          item: item,
          quantity: payload["available"] || ""
        }),
      url: payload["url"] || "/admin/shop"
    }
  end

  def build("payment_failed", payload, localize) do
    bindings = payment_bindings(payload)

    body =
      if payload["final"] in [true, "true"],
        do:
          localize.(
            "%{amount} for %{what} was declined and will not be tried again. Pay with another card to keep it.",
            bindings
          ),
        else:
          localize.(
            "%{amount} for %{what} was declined. We will try again automatically, or you can pay now with another card.",
            bindings
          )

    %{
      title: localize.("Card payment failed", %{}),
      body: body,
      url: payload["url"] || "/me/payments"
    }
  end

  def build("payment_needs_attention", payload, localize) do
    %{
      title: localize.("A card payment needs attention", %{}),
      body:
        localize.("%{amount} for %{what} failed after every retry.", payment_bindings(payload)),
      url: payload["url"] || "/admin/finance"
    }
  end

  # ADR-273: `connection` is a brand or service name (myDATA, fiskaly SIGN
  # DE …) and stays as is in every language.
  def build("fiscal_connection_failed", payload, localize) do
    %{
      title: localize.("A fiscal connection needs attention", %{}),
      body:
        localize.(
          "%{connection} stopped working. Open Billing details › Connections to fix it.",
          %{connection: payload["connection"] || ""}
        ),
      url: payload["url"] || "/admin/settings/billing"
    }
  end

  # ADR-452: documents the tax authority refused or that ran out of attempts.
  def build("fiscal_documents_not_reported", payload, localize) do
    %{
      title: localize.("Documents did not reach the tax authority", %{}),
      body:
        localize.(
          "Some documents were not accepted by %{connection}. Open Finance › Documents to see why and send them again.",
          %{connection: payload["connection"] || ""}
        ),
      url: payload["url"] || "/admin/finance?tab=documents"
    }
  end

  # ADR-379: Palee turned off a webhook; `host` is the receiver's host name.
  def build("webhook_disabled", payload, localize) do
    %{
      title: localize.("A webhook was turned off", %{}),
      body:
        localize.(
          "Palee stopped sending events to %{host}. Open the webhook to check it and turn it back on.",
          %{host: payload["host"] || ""}
        ),
      url: payload["url"] || "/admin/settings"
    }
  end

  # ADR-760 (ANR 12B): the owners' summary; `Application.ActivityLogDigest`
  # writes the title and the counts per kind in the owner's language.
  def build("activity_log_digest", payload, localize) do
    %{
      title: payload["title"] || localize.("Palee", %{}),
      body: payload["body"] || localize.("You have a new notification.", %{}),
      url: payload["url"] || "/admin/activity-log?sensitive=1"
    }
  end

  def build("shop_order_placed", payload, localize) do
    %{
      title: localize.("New shop order", %{}),
      body:
        localize.("Order #%{number} is waiting to be prepared.", %{
          number: payload["order_number"] || ""
        }),
      url: payload["url"] || "/admin/shop"
    }
  end

  def build("shop_order_ready", payload, localize) do
    %{
      title: localize.("Your order is ready", %{}),
      body:
        localize.("Order #%{number} is ready for pickup.", %{
          number: payload["order_number"] || ""
        }),
      url: payload["url"] || "/box/shop"
    }
  end

  def build("shop_order_reminder", payload, localize) do
    %{
      title: localize.("Your order is waiting for you", %{}),
      body:
        localize.("Order #%{number} is ready for pickup. Your code: %{code}.", %{
          number: payload["order_number"] || "",
          code: payload["pickup_code"] || ""
        }),
      url: payload["url"] || "/box/shop"
    }
  end

  def build("shop_order_cancelled", payload, localize) do
    %{
      title: localize.("Your order was cancelled", %{}),
      body:
        localize.("Order #%{number} was cancelled and nothing was charged.", %{
          number: payload["order_number"] || ""
        }),
      url: payload["url"] || "/box/shop"
    }
  end

  def build("shop_back_in_stock", payload, localize) do
    item =
      [payload["product_title"], payload["variant_title"]]
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.join(" · ")

    %{
      title: localize.("Back in stock", %{}),
      body: localize.("%{item} is available again.", %{item: item}),
      url: payload["url"] || "/box/shop"
    }
  end

  def build("coach_note_viewed", payload, localize) do
    %{
      title: localize.("An admin read your note", %{}),
      body:
        localize.("%{reader} read your note about %{client} at %{time}.", %{
          reader: payload["reader_nickname"] || "",
          client: payload["client_nickname"] || "",
          time: payload["read_at"] || ""
        }),
      url: payload["url"] || "/admin/users"
    }
  end

  def build("subscription_grace", payload, localize) do
    package = payload["package_name"] || localize.("your subscription", %{})

    # ADR-500: after the slack (or with none) there is no access date to name.
    body =
      case payload["grace_until"] do
        until when is_binary(until) and until != "" ->
          localize.(
            "%{package} has ended. You keep access until %{date}; renew before then to keep booking classes.",
            %{package: package, date: until}
          )

        _none ->
          localize.("%{package} ended on %{date}. Renew to book classes again.", %{
            package: package,
            date: payload["ends_on"] || ""
          })
      end

    %{
      title: localize.("Your subscription has ended", %{}),
      body: payload["body"] || body,
      url: payload["url"] || "/me/payments"
    }
  end

  def build("access_ended", payload, localize) do
    body =
      if payload["reason"] == "overdue_payment",
        do:
          localize.(
            "Your access is paused because a payment is overdue. Pay the outstanding balance to book classes again.",
            %{}
          ),
        else:
          localize.("Your access has ended. Renew your subscription to book classes again.", %{})

    cancelled = payload["cancelled_bookings"] || 0

    body =
      if cancelled > 0,
        do:
          body <>
            " " <>
            localize.("Your upcoming bookings were cancelled: %{count}.", %{count: cancelled}),
        else: body

    %{
      title: localize.("Your access has ended", %{}),
      body: payload["body"] || body,
      url: payload["url"] || "/me/payments"
    }
  end

  def build("chat_message", payload, localize) do
    title =
      if payload["context_type"] in ["assignment", "class_slot"],
        do: localize.("New message in your workout thread", %{}),
        else: localize.("New message", %{})

    %{
      title: title,
      body: payload["body"] || localize.("You received a new message.", %{}),
      url: payload["url"] || "/"
    }
  end

  def build(_type, payload, localize) do
    %{
      title: localize.("Palee", %{}),
      body: payload["body"] || localize.("You have a new notification.", %{}),
      url: payload["url"] || "/"
    }
  end

  @doc """
  ADR-850: the three answers of «Πώς πήγε;», 1 «Δύσκολα», 2 «Καλά», 3
  «Τέλεια», each with its button text.
  """
  def class_feels(localize \\ &default_localize/2) do
    [
      %{feel: 1, emoji: "😕", label: localize.("Tough", %{})},
      %{feel: 2, emoji: "🙂", label: localize.("Good", %{})},
      %{feel: 3, emoji: "🔥", label: localize.("Great", %{})}
    ]
    |> Enum.map(&Map.put(&1, :title, "#{&1.emoji} #{&1.label}"))
  end

  @doc """
  ADR-850: what the phone shows after a button of «Πριν & μετά το τμήμα»
  worked (or did not), in place of the notification.
  """
  def class_moment_follow_up(outcome, payload, localize \\ &default_localize/2)

  def class_moment_follow_up(:checked_in, payload, localize),
    do: %{
      title: localize.("✓ Checked in to %{class}", %{class: payload["class_name"] || ""}),
      body: localize.("Have a good workout! Your coach can see it already.", %{}),
      actions: []
    }

  def class_moment_follow_up(:check_in_failed, _payload, localize),
    do: %{
      title: localize.("Check-in didn't go through", %{}),
      body: localize.("Open Palee to check in.", %{}),
      actions: []
    }

  def class_moment_follow_up(:late, _payload, localize),
    do: %{
      title: localize.("Your coach knows you're running late", %{}),
      body: localize.("Check in as soon as you arrive.", %{}),
      actions: [%{action: "check_in", title: localize.("Check-in", %{})}]
    }

  def class_moment_follow_up({:felt, feel}, _payload, localize) do
    answer = Enum.find(class_feels(localize), &(&1.feel == feel))

    %{
      title: localize.("✓ %{feeling}: saved to your Journal", %{feeling: answer.title}),
      body: localize.("Want to write how it went? A few words are enough.", %{}),
      actions: [%{action: "write", title: localize.("Write how it went", %{})}]
    }
  end

  def class_moment_follow_up(:went, payload, localize),
    do: %{
      title: localize.("How did %{class} go?", %{class: payload["class_name"] || ""}),
      body: localize.("One tap and it goes in your Journal.", %{}),
      actions: feel_actions(localize)
    }

  def class_moment_follow_up(:not_today, _payload, localize),
    do: %{
      title: localize.("Okay, see you next time 💪", %{}),
      body: localize.("Nothing changes in your bookings.", %{}),
      actions: []
    }

  def class_moment_follow_up(:expired, _payload, localize),
    do: %{
      title: localize.("This has expired", %{}),
      body: localize.("Open Palee to see your class.", %{}),
      actions: []
    }

  defp feel_actions(localize),
    do: Enum.map(class_feels(localize), &%{action: "feel:#{&1.feel}", title: &1.title})

  defp went_actions(localize),
    do: [
      %{action: "went", title: localize.("Yes, I went", %{})},
      %{action: "not_today", title: localize.("Not today", %{})}
    ]

  defp event_bindings(payload),
    do: %{
      event: payload["event_title"],
      when: payload["event_when"] || payload["event_starts_at"]
    }

  defp admin_url(path, payload),
    do: AdminPath.admin_url(path, payload["organization_slug"])

  defp booking_body(payload, localize) do
    [payload["class_type_name"], payload["admin_message"]]
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.join(" · ")
    |> default_to(localize.("Open the schedule to review the latest booking state.", %{}))
  end

  defp execution_url(%{"execution_id" => execution_id}) when is_binary(execution_id),
    do: "/workouts/#{execution_id}/execute"

  defp execution_url(_payload), do: "/"

  @currency_symbols %{"EUR" => "€", "GBP" => "£", "USD" => "$", "CHF" => "CHF "}

  defp payment_bindings(payload) do
    cents =
      case payload["amount_cents"] do
        value when is_integer(value) ->
          value

        value when is_binary(value) ->
          with({cents, ""} <- Integer.parse(value), do: cents, else: (_ -> 0))

        _missing ->
          0
      end

    symbol = Map.get(@currency_symbols, payload["currency"], (payload["currency"] || "") <> " ")

    %{
      amount: symbol <> :erlang.float_to_binary(cents / 100, decimals: 2),
      what: payload["description"] || ""
    }
  end

  defp default_to("", fallback), do: fallback
  defp default_to(value, _fallback), do: value

  defp append_note(body, note) when is_binary(note) and note != "", do: body <> " " <> note
  defp append_note(body, _note), do: body

  defp default_localize(message, bindings) do
    Enum.reduce(bindings, message, fn {key, value}, copy ->
      String.replace(copy, "%{#{key}}", to_string(value))
    end)
  end

  defp season_values(payload),
    do: %{box: payload["box_name"] || "", season: payload["season_title"] || ""}

  # ISO date → 05/01/2027 (the payload keeps the ISO day).
  defp day_month_year(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> Calendar.strftime(date, "%d/%m/%Y")
      _other -> value
    end
  end

  defp day_month_year(_value), do: nil
  # ADR-871: «Μέλος box» / «Online αθλητής» at a box, «Από κοντά» at an
  # independent coach (`provider_kind: coach`).
  defp relation_label("member", "coach", localize), do: localize.("In person", %{})
  defp relation_label("both", "coach", localize), do: localize.("In person and online", %{})
  defp relation_label("member", _kind, localize), do: localize.("Box member", %{})
  defp relation_label("athlete", _kind, localize), do: localize.("Online athlete", %{})

  defp relation_label("both", _kind, localize),
    do: localize.("Box member and online athlete", %{})

  defp relation_label(_relation, _kind, _localize), do: ""

  defp relation_meaning("member", "coach", localize),
    do: localize.("you book sessions with your coach", %{})

  defp relation_meaning("member", _kind, localize),
    do: localize.("you come to the box and book classes", %{})

  defp relation_meaning("athlete", _kind, localize),
    do: localize.("your coach sends you a programme and you train wherever you like", %{})

  defp relation_meaning("both", "coach", localize),
    do: localize.("you book sessions and get a personal programme", %{})

  defp relation_meaning("both", _kind, localize),
    do: localize.("you book classes at the box and get a personal programme", %{})

  defp relation_meaning(_relation, _kind, _localize), do: ""

  defp journal_nudge_texts("first_1", l, _v),
    do:
      {l.("Your Journal is ready 📓", %{}),
       l.("One line about today. That's your first page.", %{})}

  defp journal_nudge_texts("first_3", l, _v),
    do:
      {l.("Day 3 💪", %{}),
       l.("What felt easier than on day one? Write it down, you'll want to see it later.", %{})}

  defp journal_nudge_texts("first_6", l, _v),
    do:
      {l.("Your first week 🔥", %{}),
       l.("Almost a week with Palee. How does it feel? One line is enough.", %{})}

  defp journal_nudge_texts("reg_hard", l, _v),
    do:
      {l.("What was hardest this week?", %{}),
       l.("Write it before you forget. Next time you'll know what to work on.", %{})}

  defp journal_nudge_texts("reg_feel", l, _v),
    do:
      {l.("How does your body feel today?", %{}),
       l.("Tired, sore, ready? One tap in your Journal.", %{})}

  defp journal_nudge_texts("reg_goal", l, _v),
    do:
      {l.("What are you chasing?", %{}),
       l.("Write down your next goal. Your Journal keeps it for you.", %{})}

  defp journal_nudge_texts("reg_small", l, _v),
    do:
      {l.("Small wins count", %{}),
       l.("One more rep, a better stretch, a good night's sleep. Write one down.", %{})}

  defp journal_nudge_texts("reg_wod", l, _v),
    do:
      {l.("Remember your last WOD?", %{}),
       l.("How it went, what you'd change. Two lines and it's yours.", %{})}

  defp journal_nudge_texts("reg_sleep", l, _v),
    do:
      {l.("How are you sleeping?", %{}),
       l.("Sleep shows in your training. Note it in your Journal.", %{})}

  defp journal_nudge_texts("reg_proud", l, _v),
    do:
      {l.("What made you smile this week?", %{}),
       l.("Write it in your Journal, or share it with your friends.", %{})}

  defp journal_nudge_texts("reg_line", l, _v),
    do:
      {l.("One line, that's all", %{}),
       l.("The real PR is coming back. Write one line about today.", %{})}

  defp journal_nudge_texts("reg_tomorrow", l, _v),
    do:
      {l.("What's next?", %{}),
       l.("Plan tomorrow's training in one line. You'll thank yourself.", %{})}

  defp journal_nudge_texts("social_one", l, v),
    do:
      {l.("New from %{name} today", v),
       l.("See what's new in the Feed, and share yours too.", %{})}

  defp journal_nudge_texts("social_many", l, v),
    do:
      {l.("New from %{name} and %{other} today", v),
       l.("Your friends are in the Feed. What's your news?", %{})}

  defp journal_nudge_texts("quiet7_week", l, _v),
    do:
      {l.("It's been a week", %{}),
       l.("No pressure. Whenever you're ready, one line in your Journal picks it up again.", %{})}

  defp journal_nudge_texts("quiet7_back", l, _v),
    do:
      {l.("Hey pal 👋", %{}),
       l.("Your Journal is right where you left it. How have you been?", %{})}

  defp journal_nudge_texts("quiet14_month", l, _v),
    do:
      {l.("Look how far you've come", %{}),
       l.("Your Journal keeps every WOD and PR. Open it and see.", %{})}

  defp journal_nudge_texts("quiet14_fresh", l, _v),
    do:
      {l.("A fresh page", %{}), l.("Start again with one line. The real PR is coming back.", %{})}

  # `reg_day`, and any template a newer release added.
  defp journal_nudge_texts(_template, l, _v),
    do:
      {l.("How was your day?", %{}),
       l.("Training, rest or neither: one line in your Journal.", %{})}

  defp mention_body(%{"excerpt" => excerpt}, _localize) when is_binary(excerpt) and excerpt != "",
    do: excerpt

  defp mention_body(payload, localize) do
    case {payload["source_kind"], payload["place"]} do
      {kind, place}
      when kind in ["club_post", "profile_post"] and is_binary(place) and place != "" ->
        localize.("In a post in %{place}.", %{place: place})

      {kind, _place} when kind in ["club_post", "profile_post"] ->
        localize.("In a post.", %{})

      {kind, _place} when kind in ["club_comment", "profile_comment"] ->
        localize.("In a comment.", %{})

      {"event", _place} ->
        localize.("In an event.", %{})

      {"group_message", _place} ->
        localize.("In a group chat.", %{})

      {"staff_message", _place} ->
        localize.("In a staff chat.", %{})

      {"staff_note", _place} ->
        localize.("In a staff note.", %{})

      _other ->
        localize.("In a post.", %{})
    end
  end
end
