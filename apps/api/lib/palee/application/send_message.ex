defmodule Palee.Application.SendMessage do
  @moduledoc """
  Sends a message as one of the three kinds a member receives (ADR-140 §6).

  * **Coaching message**: only a coach with an *active coaching
    relationship* to every client in the thread, whatever their role; always
    metered, one touchpoint per client. A coach's answer to a client's
    Ζητάω απάντηση is one even when the coach did not ask for it.
  * **Message from the box**: staff who may message for the gym
    (`message_from_box`) in the gym's thread with the member; not metered;
    optional topic.
  * **Chat**: everything else.

  ADR-1040: in a group chat (more than two people) a message may tag people;
  `@all` reaches everyone else in the chat.
  """

  require Logger

  alias Palee.Application.{BoxInbox, Mentions, MessageAttachments, TrackMessagingAnalytics}
  alias Palee.MessageAttachments, as: Attachments
  alias Palee.{Coaching, Finance, Messaging, Organizations}
  alias Palee.Messaging.Domain.BoxInboxPolicy

  @doc """
  Sends `params` as `sender`. `notify: false` (ADR-580) stores and shows the
  message without notifying the other side, for a message that arrives
  together with its own notification (a follower's invitation).
  """
  @body_max 5_000

  def call(sender, params, opts \\ []) do
    with {:ok, thread} <- Messaging.get_thread(params.thread_id, sender.id),
         {:ok, kind} <- kind(sender, thread, params),
         {:ok, prepared} <- prepare_attachments(sender, params),
         {:ok, params} <- with_attachments(params, prepared),
         {:ok, mentions} <- prepare_mentions(sender, thread, params) do
      kind
      |> deliver(thread, sender, Map.put(params, :notify, Keyword.get(opts, :notify, true)))
      |> attach(sender, thread, prepared)
      |> commit_mentions(sender, thread, mentions)
    end
  end

  # ADR-1090: uploads and a location; with them the text may be empty.
  defp prepare_attachments(sender, params) do
    MessageAttachments.prepare(%{user_id: sender.id}, %{
      "media_ids" => Map.get(params, :media_ids),
      "location" => Map.get(params, :location)
    })
  end

  defp with_attachments(params, prepared) do
    if MessageAttachments.any?(prepared) do
      case Attachments.body(Map.get(params, :body), true, @body_max) do
        {:ok, body} ->
          {:ok, params |> Map.put(:body, body) |> Map.merge(MessageAttachments.initial(prepared))}

        {:error, :body_too_long} ->
          {:error, :box_message_too_long}

        {:error, _invalid} ->
          {:error, :message_body_required}
      end
    else
      {:ok, params}
    end
  end

  defp attach({:ok, message}, sender, thread, prepared) do
    ref = %{
      type: "messaging_message",
      id: message.id,
      author_id: sender.id,
      organization_id: thread.organization_id
    }

    case MessageAttachments.attach(prepared, %{user_id: sender.id}, ref) do
      :ok -> :ok
      error -> Logger.warning("message #{message.id} attachments not attached: #{inspect(error)}")
    end

    {:ok, Messaging.get_message(message.id) || message}
  end

  defp attach(result, _sender, _thread, _prepared), do: result

  defp prepare_mentions(sender, thread, params) do
    if group?(thread) do
      Mentions.prepare(
        mention_scope(sender, thread),
        "group_message",
        nil,
        Map.get(params, :body),
        organization_id: thread.organization_id,
        may_all?: true,
        may_class?: Mentions.class_rule(thread.organization_id, sender.id),
        expand:
          Mentions.group_expander(thread.organization_id, fn ->
            other_participants(thread, sender.id)
          end)
      )
    else
      {:ok, nil}
    end
  end

  defp commit_mentions({:ok, %{id: id}} = result, sender, thread, %{} = plan) do
    url = "/messages?thread=#{thread.id}"
    plan = %{plan | opts: Keyword.put(plan.opts, :url, url)}
    :ok = Mentions.commit(mention_scope(sender, thread), plan, id)
    result
  end

  defp commit_mentions(result, _sender, _thread, _plan), do: result

  defp group?(%{participants: participants}) when is_list(participants),
    do: length(participants) > 2

  defp group?(_thread), do: false

  defp mention_scope(sender, %{organization_id: organization_id}) when is_binary(organization_id),
    do: %{user_id: sender.id, organization_id: organization_id}

  defp mention_scope(sender, _thread), do: %{user_id: sender.id}

  defp delivery(params), do: %{reservations: [], notify: Map.get(params, :notify, true)}

  defp deliver({:coaching_message, clients}, thread, _sender, params) do
    delivery_id = Map.get(params, :client_operation_id) || Ecto.UUID.generate()
    params = params |> Map.put(:message_type, :coaching_message) |> Map.delete(:topic)

    with {:ok, reservations} <- reserve_touchpoints(clients, delivery_id, gym_today(thread)),
         {:ok, message} <- send_or_release(params, reservations, delivery_id) do
      TrackMessagingAnalytics.call({:ok, message})
    end
  end

  defp deliver(:box_message, _thread, _sender, params) do
    params
    |> Map.put(:message_type, :box_message)
    |> Messaging.send_message(delivery(params))
    |> TrackMessagingAnalytics.call()
  end

  # ADR-282: the person writing to the box may say what it is about.
  defp deliver(:chat, %{context_type: :box} = thread, sender, params) do
    params
    |> Map.put(:message_type, :chat)
    |> then(fn params ->
      if thread.context_id == sender.id, do: params, else: Map.delete(params, :topic)
    end)
    |> Messaging.send_message(%{reservations: []})
    |> TrackMessagingAnalytics.call()
  end

  defp deliver(:chat, _thread, _sender, params) do
    params
    |> Map.put(:message_type, :chat)
    |> Map.delete(:topic)
    |> Messaging.send_message(%{reservations: []})
    |> TrackMessagingAnalytics.call()
  end

  # The gym's thread with a person: the box's inbox and the coaches brought
  # in write for the box (ADR-282), the person chats.
  defp kind(sender, %{context_type: :box} = thread, _params) do
    cond do
      thread.context_id == sender.id -> {:ok, :chat}
      writes_for_box?(sender, thread) -> {:ok, :box_message}
      true -> {:error, :forbidden}
    end
  end

  defp kind(sender, thread, params) do
    requested = Map.get(params, :message_type)
    clients = other_participants(thread, sender.id)

    cond do
      requested == :box_message ->
        {:error, :box_message_outside_box_thread}

      requested == :coaching_message ->
        if coaches_all?(thread, sender.id, clients),
          do: {:ok, {:coaching_message, clients}},
          else: {:error, :no_coaching_relationship}

      answering_reply_request?(thread, sender.id) and coaches_all?(thread, sender.id, clients) ->
        {:ok, {:coaching_message, clients}}

      true ->
        {:ok, :chat}
    end
  end

  defp other_participants(thread, sender_id),
    do: thread.participants |> Enum.map(& &1.user_id) |> Enum.reject(&(&1 == sender_id))

  defp coaches_all?(_thread, _sender_id, []), do: false

  defp coaches_all?(thread, sender_id, clients) do
    context = %{organization_id: thread.organization_id}
    Enum.all?(clients, &Coaching.coaches?(context, sender_id, &1))
  end

  # The thread's latest message is a client's Ζητάω απάντηση (ADR-139 §7).
  defp answering_reply_request?(%{context_type: :direct} = thread, sender_id) do
    case Messaging.list_messages(thread.id, %{actor_id: sender_id, limit: 1}) do
      {:ok, [%{subject_id: subject_id, sender_id: author}]}
      when is_binary(subject_id) and author != sender_id ->
        true

      _other ->
        false
    end
  end

  defp answering_reply_request?(_thread, _sender_id), do: false

  defp writes_for_box?(sender, thread),
    do:
      BoxInboxPolicy.writes_for_box?(
        thread,
        sender.id,
        BoxInbox.lens(sender, thread.organization_id)
      )

  # ADR-179: the allowance day is the gym's.
  defp gym_today(%{organization_id: organization_id}) when is_binary(organization_id),
    do: Organizations.local_today(organization_id)

  defp gym_today(_thread), do: Date.utc_today()

  defp reserve_touchpoints(recipients, delivery_id, today) do
    Enum.reduce_while(recipients, {:ok, []}, fn recipient_id, {:ok, reservations} ->
      case Finance.reserve_entitlement(recipient_id, %{
             channel: :coach_messaging,
             capability: :receive_coaching_touchpoints,
             allowance: :coaching_touchpoints,
             quantity: 1,
             occurred_on: today,
             source_context: "messaging",
             source_id: delivery_id,
             idempotency_key: "coach-check-in:#{delivery_id}:#{recipient_id}",
             metadata: %{"kind" => "coach_check_in"}
           }) do
        {:ok, reservation} ->
          {:cont, {:ok, [{recipient_id, reservation} | reservations]}}

        error ->
          release(reservations, "Coaching-message entitlement reservation failed")
          {:halt, error}
      end
    end)
  end

  defp send_or_release(params, reservations, delivery_id) do
    delivery = %{
      reservations:
        Enum.flat_map(reservations, fn
          {_recipient_id, %{id: nil}} ->
            []

          {recipient_id, %{id: reservation_id}} ->
            [
              %{
                recipient_id: recipient_id,
                reservation_id: reservation_id,
                delivery_id: delivery_id
              }
            ]
        end)
    }

    case Messaging.send_message(params, delivery) do
      {:ok, message} ->
        {:ok, message}

      {:error, reason} ->
        release(reservations, "Coaching message was not created")
        {:error, reason}
    end
  end

  defp release(reservations, reason) do
    Enum.each(reservations, fn
      {_recipient_id, %{id: nil}} ->
        :ok

      {_recipient_id, %{id: reservation_id}} ->
        Finance.release_entitlement(reservation_id, %{
          reason: reason,
          idempotency_key: "coach-check-in-release:#{reservation_id}"
        })
    end)

    :ok
  end
end
