defmodule Palee.Application.ClassMomentActions do
  @moduledoc """
  The buttons of «Πριν & μετά το τμήμα» (ADR-850) and the class's
  «Πώς πήγε;».

  A phone answers a button from the lock screen, without a session: each
  notification carries a token signed with the endpoint secret that names
  the moment, the box, the class, the seat and the person, and when its
  buttons stop working (the class's end before it, a day after it). The
  token does only what its buttons say, for that one seat:

    * `check_in` - the member's own check-in (`CheckInToClass`, the same
      rules and window as in the app);
    * `late` - «Αργώ λίγο»: the class's coach hears it (the schedule
      planners when the class has no coach), once per person and class;
    * `feel:1..3` - «Πώς πήγε;»: the class's mood note in the Journal;
    * `went` / `not_today` - ADR-1050, after a class without a check-in:
      «Ναι, πήγα» asks «Πώς πήγε;», «Όχι σήμερα» takes the question away
      (the Feed card too) and changes no attendance.

  Every answer says what the phone shows next in place of the notification,
  in the person's language. Inside the app the same mood is read and set
  with `get_feel/3` and `put_feel/4` (the class's log, ANR pick 6B).
  """

  alias Palee.Application.{CheckInToClass, GetWorkoutExecution}

  alias Palee.{
    Execution,
    Identity,
    Journal,
    Localization,
    Notifications,
    Organizations,
    Scheduling
  }

  alias Palee.Application.SignedToken
  alias Palee.Notifications.Domain.PushMessageBuilder
  alias Palee.Organizations.Domain.AdminPath
  alias Palee.Organizations.OrganizationStore
  alias Palee.Scheduling.Domain.ClassMoments
  alias Palee.TimeZones.ZonedTime

  @salt "class-moment-action"
  # The longest a token is ever good for; each one carries its own end too.
  @max_age_seconds 2 * 24 * 3600

  @doc "The token a moment's notification carries for its buttons."
  def token(moment, seat, %DateTime{} = now) when moment in [:before, :after] do
    expires_at = DateTime.to_unix(now) + ClassMoments.action_max_age_seconds(moment, seat, now)

    SignedToken.sign(@salt, %{
      "m" => Atom.to_string(moment),
      "o" => seat.organization_id,
      "s" => seat.scheduled_class_id,
      "b" => seat.booking_id,
      "u" => seat.user_id,
      "e" => expires_at
    })
  end

  @doc """
  Answers one button. `{:ok, follow_up}` with the `title`, `body` and
  `actions` the phone shows next (also when the token's time is over), or
  `{:error, :invalid_token}` / `{:error, :invalid_action}`.
  """
  def perform(token, action, notification_id \\ nil, now \\ DateTime.utc_now())

  def perform(token, action, notification_id, %DateTime{} = now)
      when is_binary(token) and is_binary(action) do
    with {:ok, claims} <- verify(token),
         {:ok, parsed} <- parse_action(claims["m"], action) do
      locale = locale(claims["u"])
      localize = fn message, bindings -> Localization.translate(locale, message, bindings) end
      context = %{organization_id: claims["o"]}

      outcome =
        if now_unix(now) > claims["e"],
          do: :expired,
          else: run(parsed, context, claims, localize, now)

      mark_read(claims["u"], notification_id)
      slot = Scheduling.get_slot(context, claims["s"])

      {:ok,
       outcome
       |> PushMessageBuilder.class_moment_follow_up(
         %{"class_name" => slot && slot.name},
         localize
       )
       |> Map.put(:url, follow_up_url(outcome, claims))}
    end
  end

  def perform(_token, _action, _notification_id, _now), do: {:error, :invalid_token}

  @doc "The person's «Πώς πήγε;» of a class: 1..3, or nil when not answered."
  def get_feel(%{organization_id: _} = context, %{id: user_id}, scheduled_class_id) do
    with {:ok, _slot} <- feelable_class(context, user_id, scheduled_class_id) do
      note =
        Journal.with_context(%{user_id: user_id}, fn ->
          Journal.get_class_feel(user_id, scheduled_class_id)
        end)

      {:ok, %{feel: note && note.feel, note_id: note && note.id}}
    end
  end

  @doc """
  Sets the person's «Πώς πήγε;» of a class they held an approved seat in
  (or were marked at), once it started; never when the staff marked them as
  not there.
  """
  def put_feel(%{organization_id: _} = context, %{id: user_id}, scheduled_class_id, feel) do
    with {:ok, feel} <- cast_feel(feel),
         {:ok, slot} <- feelable_class(context, user_id, scheduled_class_id),
         {:ok, note} <- write_feel(context, user_id, slot, feel, DateTime.utc_now()) do
      {:ok, %{feel: note.feel, note_id: note.id}}
    end
  end

  @doc """
  ADR-1050: «Όχι σήμερα» inside the app. The class's «Πώς πήγε;» goes away
  (notification and Feed card) for someone who held a seat in it; nothing
  else changes, attendance included.
  """
  def not_today(%{organization_id: _} = context, %{id: user_id}, scheduled_class_id) do
    with {:ok, slot_id} <- cast_uuid(scheduled_class_id),
         %{} = slot <- Scheduling.get_slot(context, slot_id),
         %{} <- Scheduling.get_approved_booking_for_class(context, user_id, slot_id) do
      forget_question(slot, user_id)
    else
      _none -> {:error, :not_found}
    end
  end

  defp forget_question(slot, user_id),
    do:
      Notifications.delete_by_dedupe_key(
        user_id,
        ClassMoments.dedupe_key(:after, %{
          scheduled_class_id: slot.id,
          user_id: user_id,
          scheduled_at: slot.scheduled_at
        })
      )

  @doc """
  The class a run of the timer was of (`class_booking`), for the
  «Πώς πήγε;» step of the finish wizard (ANR 2026-11-30: one place, two
  ways in). `{:error, :not_found}` for any other run.
  """
  def execution_feel(%{id: user_id} = actor, execution_id) do
    with {:ok, context, slot_id} <- execution_class(actor, execution_id),
         {:ok, feel} <- get_feel(context, %{id: user_id}, slot_id) do
      {:ok, Map.put(feel, :scheduled_class_id, slot_id)}
    end
  end

  def put_execution_feel(%{id: user_id} = actor, execution_id, feel) do
    with {:ok, context, slot_id} <- execution_class(actor, execution_id),
         {:ok, answer} <- put_feel(context, %{id: user_id}, slot_id, feel) do
      {:ok, Map.put(answer, :scheduled_class_id, slot_id)}
    end
  end

  defp execution_class(%{id: user_id} = actor, execution_id) do
    with {:ok, _id} <- cast_uuid(execution_id),
         {:ok, %{source: source, organization_id: organization_id} = execution}
         when is_binary(organization_id) <- GetWorkoutExecution.call(execution_id, actor),
         "class_booking" <- to_string(source),
         booking_id when is_binary(booking_id) <- execution.source_reference_id,
         context = %{organization_id: organization_id, user_id: user_id},
         %{scheduled_class_id: slot_id} when is_binary(slot_id) <-
           Scheduling.get_booking_execution_access(context, booking_id, user_id) do
      {:ok, context, slot_id}
    else
      _not_a_class_run -> {:error, :not_found}
    end
  end

  defp cast_uuid(value) do
    case Ecto.UUID.cast(value) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :not_found}
    end
  end

  defp feelable_class(context, user_id, scheduled_class_id) do
    with {:ok, slot_id} <- Ecto.UUID.cast(scheduled_class_id),
         %{} = slot <- Scheduling.get_slot(context, slot_id),
         {:ok, _booking_id} <-
           Execution.authorize_training_log_class(
             %{
               slot: slot,
               booking: Scheduling.get_approved_booking_for_class(context, user_id, slot_id),
               attendance: Scheduling.get_attendance_for_user_class(context, user_id, slot_id)
             },
             DateTime.utc_now()
           ) do
      {:ok, slot}
    else
      :error -> {:error, :not_found}
      nil -> {:error, :not_found}
      {:error, _reason} = error -> error
    end
  end

  # Runs the button for the seat the token names.
  defp run(:check_in, context, claims, _localize, now) do
    case CheckInToClass.call(context, %{id: claims["u"]}, claims["b"], now) do
      {:ok, _attendance} -> :checked_in
      _error -> :check_in_failed
    end
  end

  defp run(:late, context, claims, _localize, _now) do
    case Scheduling.get_slot(context, claims["s"]) do
      %{} = slot ->
        tell_late(slot, claims["u"])
        :late

      nil ->
        :expired
    end
  end

  defp run(:went, _context, _claims, _localize, _now), do: :went

  defp run(:not_today, context, claims, _localize, _now) do
    case Scheduling.get_slot(context, claims["s"]) do
      %{} = slot ->
        forget_question(slot, claims["u"])
        :not_today

      nil ->
        :expired
    end
  end

  defp run({:feel, feel}, context, claims, _localize, now) do
    case Scheduling.get_slot(context, claims["s"]) do
      %{} = slot ->
        case write_feel(context, claims["u"], slot, feel, now) do
          {:ok, _note} -> {:felt, feel}
          _error -> :expired
        end

      nil ->
        :expired
    end
  end

  # The mood note reads «🔥 Τέλεια · CrossFit» in the person's language.
  defp write_feel(%{organization_id: organization_id}, user_id, slot, feel, now) do
    locale = locale(user_id)
    localize = fn message, bindings -> Localization.translate(locale, message, bindings) end
    answer = Enum.find(PushMessageBuilder.class_feels(localize), &(&1.feel == feel))

    Journal.with_context(%{user_id: user_id}, fn ->
      Journal.put_class_feel(
        user_id,
        organization_id,
        slot.id,
        %{
          feel: feel,
          body: "#{answer.title} · #{slot.name}",
          written_tz: Organizations.organization_timezone(organization_id)
        },
        now
      )
    end)
  end

  defp tell_late(slot, user_id) do
    zone = Organizations.organization_timezone(slot.organization_id)
    person = Identity.find_by_id(user_id)

    payload = %{
      organization_id: slot.organization_id,
      scheduled_class_id: slot.id,
      member_user_id: user_id,
      person_nickname: person && person.nickname,
      class_name: slot.name,
      class_starts_at: slot.scheduled_at,
      class_when: ZonedTime.format(slot.scheduled_at, zone),
      url: AdminPath.admin_url("/admin/schedule?open_slot=#{slot.id}", slug(slot.organization_id))
    }

    slot
    |> late_recipients()
    |> Enum.each(fn recipient ->
      Notifications.dispatch_event(
        :class_member_late,
        Map.merge(payload, %{
          user_id: recipient,
          dedupe_key: "class_member_late:#{slot.id}:#{user_id}:#{recipient}"
        })
      )
    end)
  end

  defp late_recipients(%{coach_user_id: coach}) when is_binary(coach), do: [coach]

  defp late_recipients(slot),
    do: Organizations.list_user_ids_with_capability(slot.organization_id, :manage_schedule)

  defp follow_up_url({:felt, _feel}, claims), do: journal_url(claims)
  defp follow_up_url(_outcome, claims), do: AdminPath.admin_url("/box", slug(claims["o"]))

  defp journal_url(claims),
    do: AdminPath.admin_url("/journal?log_class=#{claims["s"]}", slug(claims["o"]))

  defp verify(token) do
    case SignedToken.verify(@salt, token, max_age: @max_age_seconds) do
      {:ok, %{"m" => moment, "o" => _, "s" => _, "b" => _, "u" => _, "e" => expires} = claims}
      when moment in ["before", "after"] and is_integer(expires) ->
        {:ok, claims}

      _invalid ->
        {:error, :invalid_token}
    end
  end

  defp parse_action("before", "check_in"), do: {:ok, :check_in}
  defp parse_action("before", "late"), do: {:ok, :late}

  defp parse_action("after", "went"), do: {:ok, :went}
  defp parse_action("after", "not_today"), do: {:ok, :not_today}

  defp parse_action("after", "feel:" <> value) do
    case cast_feel(value) do
      {:ok, feel} -> {:ok, {:feel, feel}}
      error -> error
    end
  end

  defp parse_action(_moment, _action), do: {:error, :invalid_action}

  defp cast_feel(value) when is_integer(value) do
    if value in Journal.class_feels(), do: {:ok, value}, else: {:error, :invalid_action}
  end

  defp cast_feel(value) when is_binary(value) do
    case Integer.parse(value) do
      {feel, ""} -> cast_feel(feel)
      _other -> {:error, :invalid_action}
    end
  end

  defp cast_feel(_value), do: {:error, :invalid_action}

  defp mark_read(user_id, notification_id) when is_binary(notification_id) do
    case Ecto.UUID.cast(notification_id) do
      {:ok, id} -> Notifications.mark_read(user_id, id)
      :error -> :ok
    end
  end

  defp mark_read(_user_id, _notification_id), do: :ok

  defp locale(user_id) do
    case Identity.find_by_id(user_id) do
      %{preferred_locale: locale} when is_binary(locale) -> locale
      _missing -> "en"
    end
  end

  defp slug(organization_id) do
    case OrganizationStore.get_organization_by_id(organization_id) do
      %{slug: slug} -> slug
      _missing -> nil
    end
  end

  defp now_unix(now), do: DateTime.to_unix(now)
end
