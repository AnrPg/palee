defmodule Palee.Application.Undo.Settings.Integrations do
  @moduledoc """
  ADR-860: undo of the box's integrations and messaging settings: a webhook
  endpoint's events, description or switch; the SMS/Viber
  connection's senders, channels, budget and quiet hours; the box's wording
  of a message; an automation recipe.

  Secrets never go into an undo: a save that sets a credential, rotates
  the webhook address or changes the provider offers nothing; a webhook's
  URL (it often carries a token) is never stored, labelled or offered; an
  endpoint deleted or created (its signing secret) is not undone. An
  automation switched off that cancelled queued messages offers nothing:
  those messages cannot be queued again.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Automations.StaffAutomations
  alias Palee.Application.Channels.ChannelSettings
  alias Palee.Application.Integrations.IntegrationSettings
  alias Palee.Application.Undo.Settings.Fields
  alias Palee.{Automations, Channels, Integrations}

  # Never the URL: it often carries a token (Zapier, Slack), like a secret.
  @endpoint_fields ~w(events description status)
  @connection_fields ~w(account_mode account_id base_url sms_sender viber_sender whatsapp_sender
                        channels channel_order default_country monthly_budget_cents quiet_start
                        quiet_end)
  @connection_pairs [~w(quiet_start quiet_end), ~w(channels channel_order)]
  @secret_params ~w(secret webhook_secret)a
  @template_fields ~w(body provider_template_id approval_status variable_names)
  @recipe_fields ~w(enabled channels delay_minutes subject body settings)

  def reversible_keys do
    %{
      "integration.webhook_update" => ~w(integration.webhook_restore),
      "channel.settings_save" => ~w(channel.settings_restore),
      "channel.template_save" => ~w(channel.template_restore),
      "channel.template_delete" => ~w(channel.template_restore),
      "automation.update" => ~w(automation.restore)
    }
  end

  # ── Offers ──────────────────────────────────────────────────────────────

  @doc """
  An endpoint's events, description or switch the change touched. A new
  address is treated like a rotated secret (it often carries a token):
  nothing is offered, and the label is the description or the host only.
  """
  def offer_webhook({:ok, %{url: url} = before}, %{url: url} = endpoint) do
    Fields.offer(
      "integration.webhook_restore",
      %{"id" => endpoint.id},
      Fields.changed(endpoint_view(before), endpoint_view(endpoint), @endpoint_fields),
      endpoint_label(endpoint)
    )
  end

  def offer_webhook(_before, _endpoint), do: :ok

  defp endpoint_label(%{description: description})
       when is_binary(description) and description != "",
       do: description

  defp endpoint_label(%{url: url}) when is_binary(url), do: URI.parse(url).host
  defp endpoint_label(_endpoint), do: nil

  @doc "The connection's plain settings, unless the save touched a credential or the provider."
  def offer_connection(nil, _params, _now), do: :ok

  def offer_connection(before, params, now) do
    if credentials?(params) or before.provider != now.provider,
      do: :ok,
      else:
        Fields.offer(
          "channel.settings_restore",
          %{},
          Fields.changed(
            connection_view(before),
            connection_view(now),
            @connection_fields,
            @connection_pairs
          ),
          nil
        )
  end

  @doc "A message's wording in one language and channel, before and after (nil: Palee's)."
  def offer_template(key, locale, channel, before, now) do
    before = template_view(before)
    now = template_view(now)

    if before != now do
      base = %{"key" => key, "locale" => locale, "channel" => channel}

      Palee.Undo.offer(%{
        undo: {"channel.template_restore", Map.merge(base, %{"row" => before, "expect" => now})},
        redo: {"channel.template_restore", Map.merge(base, %{"row" => now, "expect" => before})},
        label: key
      })
    else
      :ok
    end
  end

  @doc "The box's row for a message, language and channel, or nil."
  def template(context, key, locale, channel) do
    channel = channel || "any"

    context
    |> Channels.list_templates()
    |> Enum.find_value(fn group ->
      if group.key == key,
        do: Enum.find(group.custom, &(&1.locale == locale and &1.channel == channel))
    end)
  end

  @doc "A recipe's fields the change touched; nothing when it cancelled queued messages."
  def offer_recipe(_key, _before, _now, cancelled) when is_integer(cancelled) and cancelled > 0,
    do: :ok

  def offer_recipe(key, before, now, _cancelled) do
    Fields.offer(
      "automation.restore",
      %{"recipe" => key},
      Fields.changed(recipe_view(before), recipe_view(now), @recipe_fields),
      key
    )
  end

  # ── Operations ──────────────────────────────────────────────────────────

  def run(
        "integration.webhook_restore",
        %{"id" => id, "set" => set, "expect" => expected},
        context
      ) do
    with {:ok, endpoint} <- current_endpoint(context, id),
         :ok <- expect(Fields.reads?(endpoint_view(endpoint), expected)),
         {:ok, _endpoint} <- IntegrationSettings.update_webhook(context, id, set),
         do: {:ok, %{}}
  end

  def run("channel.settings_restore", %{"set" => set, "expect" => expected}, context) do
    current = Channels.connection(context)

    with :ok <- expect(not is_nil(current) and Fields.reads?(connection_view(current), expected)),
         {:ok, _result} <- ChannelSettings.save(context, set),
         do: {:ok, %{}}
  end

  def run("channel.template_restore", %{"key" => key, "locale" => locale} = args, context) do
    channel = args["channel"]
    current = template_view(template(context, key, locale, channel))

    with :ok <- expect(current == args["expect"]) do
      restore_template(context, key, %{"locale" => locale, "channel" => channel}, args["row"])
    end
  end

  def run("automation.restore", %{"recipe" => key, "set" => set, "expect" => expected}, context) do
    with {:ok, recipe} <- Automations.fetch_recipe(key),
         current =
           StaffAutomations.present(recipe, Automations.get_automation(context, key), %{}, "el"),
         :ok <- expect(Fields.reads?(recipe_view(current), expected)),
         {:ok, _view} <- StaffAutomations.update(context, key, set),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ─────────────────────────────────────────────────────────────

  defp restore_template(context, key, where, nil) do
    :ok = ChannelSettings.delete_template(context, key, where)
    {:ok, %{}}
  end

  defp restore_template(context, key, where, row) do
    with {:ok, _row} <- ChannelSettings.save_template(context, key, Map.merge(row, where)),
         do: {:ok, %{}}
  end

  defp current_endpoint(context, id) do
    case Integrations.get_endpoint(context, id) do
      {:ok, endpoint} -> {:ok, endpoint}
      _gone -> {:error, :conflict}
    end
  end

  defp credentials?(params) do
    Enum.any?(@secret_params, &present?(param(params, &1))) or
      param(params, :rotate_webhook) == true
  end

  defp param(params, key), do: Map.get(params, key, Map.get(params, Atom.to_string(key)))

  defp present?(value), do: is_binary(value) and String.trim(value) != ""

  defp endpoint_view(endpoint), do: Fields.view(endpoint, atoms(@endpoint_fields))

  defp connection_view(connection),
    do: connection |> Channels.public_connection() |> Fields.view(atoms(@connection_fields))

  defp template_view(nil), do: nil
  defp template_view(%{} = row) when is_map_key(row, "body"), do: Map.take(row, @template_fields)
  defp template_view(row), do: Fields.view(row, atoms(@template_fields))

  defp recipe_view(view), do: Fields.view(view, atoms(@recipe_fields))

  defp atoms(fields), do: Enum.map(fields, &String.to_existing_atom/1)
end
