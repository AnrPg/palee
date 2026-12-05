defmodule Palee.Notifications.Domain.PushMessageBuilderTest do
  use ExUnit.Case, async: true

  alias Palee.Notifications.Domain.PushMessageBuilder

  test "builds workout note copy with selected text and route" do
    message =
      PushMessageBuilder.build("workout_note", %{
        "execution_id" => "execution-123",
        "note" => %{
          "selected_text" => "Push Press",
          "note_text" => "Felt unstable overhead"
        }
      })

    assert message.title == "Workout annotation"
    assert message.body =~ "Push Press"
    assert message.body =~ "Felt unstable overhead"
    assert message.url == "/workouts/execution-123/execute"
  end

  test "builds the calm notice of new rank skills (ADR-400 follow-up)" do
    message =
      PushMessageBuilder.build("rank_skills_checked", %{"rank_name" => "Blue", "count" => 2})

    assert message.title == "New skills"
    assert message.body == "Your coach ticked new skills for Blue."
    assert message.url == "/box/ranks"
  end

  test "builds booking approval copy with schedule route" do
    message =
      PushMessageBuilder.build("booking_approved", %{
        "class_type_name" => "CrossFit Foundations"
      })

    assert message.title == "Class bookings approved"
    assert message.body =~ "one or more"
    assert message.url == "/box/schedule"
  end

  test "builds consolidated workout assignment copy with athlete route" do
    message = PushMessageBuilder.build("workout_assigned", %{})

    assert message.title == "New workouts assigned"
    assert message.body =~ "one or more"
    assert message.url == "/box/workouts"
  end

  test "builds workout assignment request copy with personal coaching route" do
    message =
      PushMessageBuilder.build("workout_assignment_requested", %{
        "athlete_nickname" => "Atlas",
        "requested_for" => "2026-07-21",
        "note" => "Strength focus"
      })

    assert message.title == "Workout assignment requested"
    assert message.body =~ "Atlas"
    assert message.body =~ "2026-07-21"
    assert message.url == "/admin/coaching-assignments?date=2026-07-21"
  end

  test "builds review submission copy with admin reviews route" do
    message =
      PushMessageBuilder.build("review_submitted", %{
        "rating" => 4,
        "target_type" => "class_slot"
      })

    assert message.title == "New review submitted"
    assert message.body =~ "4/5"
    assert message.url == "/admin/reviews"
  end

  test "scopes admin deep links to the organization the notification belongs to" do
    assert PushMessageBuilder.build("review_submitted", %{
             "rating" => 4,
             "target_type" => "class_slot",
             "organization_slug" => "atlas-gym"
           }).url == "/org/atlas-gym/admin/reviews"

    assert PushMessageBuilder.build("workout_assignment_requested", %{
             "athlete_nickname" => "Atlas",
             "requested_for" => "2026-07-21",
             "organization_slug" => "atlas-gym"
           }).url == "/org/atlas-gym/admin/coaching-assignments?date=2026-07-21"
  end

  test "renders system copy through the supplied locale function while preserving authored text" do
    localize = fn message, bindings ->
      "el:" <>
        Enum.reduce(bindings, message, fn {key, value}, copy ->
          String.replace(copy, "%{#{key}}", to_string(value))
        end)
    end

    message =
      PushMessageBuilder.build(
        "athlete_message",
        %{"sender_nickname" => "Νίκη", "body" => "User-authored body"},
        localize
      )

    assert message.title == "el:Message from Νίκη"
    assert message.body == "User-authored body"
  end

  # ADR-196: fallbacks name pages that exist on the web.
  test "fallback urls open current web routes" do
    assert PushMessageBuilder.build("partner_match", %{}).url == "/messages?filter=partners"
    assert PushMessageBuilder.build("partner_message", %{}).url == "/messages?filter=partners"

    assert PushMessageBuilder.build("journal_export_ready", %{}).url ==
             "/me/settings#journal-export"

    assert PushMessageBuilder.build("package_expiring", %{}).url == "/me/payments"
    assert PushMessageBuilder.build("form_review_completed", %{}).url == "/box/coach"
    assert PushMessageBuilder.build("appointment_cancelled", %{}).url == "/box/appointments"
  end

  # ADR-393: a WOD the person already performed was edited.
  test "builds the WOD-changed notice with its Journal link" do
    message =
      PushMessageBuilder.build("logged_workout_changed", %{
        "workout_title" => "Fran",
        "url" => "/journal?entry=e1"
      })

    assert message.title == "The WOD changed"
    assert message.body == "Fran changed after you did it. See it as it was in your Journal."
    assert message.url == "/journal?entry=e1"

    untitled = PushMessageBuilder.build("logged_workout_changed", %{})
    assert untitled.body == "A WOD you did changed. See it as it was in your Journal."
    assert untitled.url == "/journal"
  end

  # ADR-397: the Palee team's decision on a reported review.
  test "builds the review report outcome and the author's notice" do
    kept = PushMessageBuilder.build("box_review_report_decided", %{"outcome" => "keep"})
    assert kept.title == "Your report was decided"
    assert kept.body == "The Palee team checked the review you reported and kept it."
    assert kept.url == "/box"

    hidden =
      PushMessageBuilder.build("box_review_report_decided", %{
        "outcome" => "hide",
        "url" => "/box#reviews"
      })

    assert hidden.body == "The Palee team hid the review you reported."
    assert hidden.url == "/box#reviews"

    removed = PushMessageBuilder.build("box_review_moderated", %{"outcome" => "remove"})
    assert removed.title == "The Palee team removed your review"
    assert removed.body == "See why and what you can do."

    assert PushMessageBuilder.build("box_review_moderated", %{"outcome" => "hide"}).title ==
             "The Palee team hid your review"

    restored = PushMessageBuilder.build("box_review_moderated", %{"outcome" => "restore"})
    assert restored.title == "The Palee team restored your review"
    assert restored.body == "Your review shows again in the box's reviews."
  end

  describe "ADR-850 «Πριν & μετά το τμήμα»" do
    test "5′ before: the motivation first, the class, check-in and «Αργώ λίγο»" do
      message =
        PushMessageBuilder.build("class_starting_soon", %{
          "class_name" => "CrossFit",
          "opening" => 1
        })

      assert message.title == "Today counts 🔥"
      assert message.body == "CrossFit in 5′.\nAt the box? Check in with one tap."
      assert Enum.map(message.actions, & &1.action) == ["check_in", "late"]
    end

    test "15′ after: «Well done» only with a check-in, three feelings" do
      with_check_in =
        PushMessageBuilder.build("class_how_did_it_go", %{
          "class_name" => "CrossFit",
          "checked_in" => true
        })

      without = PushMessageBuilder.build("class_how_did_it_go", %{"class_name" => "CrossFit"})

      assert with_check_in.title == "How did CrossFit go?"
      assert with_check_in.body =~ "Well done"
      assert Enum.map(with_check_in.actions, & &1.action) == ["feel:1", "feel:2", "feel:3"]
      # ADR-1050: without a check-in it first asks whether the person went.
      assert without.title == "Did you make it to CrossFit?"
      refute without.body =~ "Well done"
      assert Enum.map(without.actions, & &1.action) == ["went", "not_today"]
    end

    test "follow-ups say what happened and offer the next step" do
      assert %{actions: [%{action: "write"}], title: title} =
               PushMessageBuilder.class_moment_follow_up({:felt, 3}, %{}, fn m, b ->
                 Enum.reduce(b, m, fn {k, v}, acc -> String.replace(acc, "%{#{k}}", v) end)
               end)

      assert title =~ "Great"

      assert %{actions: [%{action: "check_in"}]} =
               PushMessageBuilder.class_moment_follow_up(:late, %{})

      assert %{title: "How did CrossFit go?", actions: feels} =
               PushMessageBuilder.class_moment_follow_up(:went, %{"class_name" => "CrossFit"})

      assert Enum.map(feels, & &1.action) == ["feel:1", "feel:2", "feel:3"]
      assert %{actions: []} = PushMessageBuilder.class_moment_follow_up(:not_today, %{})
    end
  end

  # ADR-860: a coach's self-assignment undone corrects the news.
  test "a coach assignment undone reads as taken back" do
    payload = %{"coach_nickname" => "Νίκη", "client_nickname" => "Άρης"}

    assert PushMessageBuilder.build("coach_client_assigned", payload).body ==
             "Νίκη is now coaching Άρης."

    undone = PushMessageBuilder.build("coach_client_assigned", Map.put(payload, "undone", true))
    assert undone.title == "A coach assignment was undone"
    assert undone.body == "Νίκη is no longer coaching Άρης: the assignment was undone."
  end
end
