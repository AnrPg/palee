defmodule Palee.Application.Channels.ChannelSettings do
  @moduledoc """
  Staff › Ρυθμίσεις › Μηνύματα SMS/Viber (ADR-348/349/350): the provider
  connection, «Δοκιμή σύνδεσης», the month's cost against the budget cap,
  quiet hours and the wording of messages. The secret is never returned.
  """

  alias Palee.Application.Channels.SendThroughChannel
  alias Palee.Application.Undo.Settings.Integrations, as: IntegrationsUndo
  alias Palee.Channels

  @doc "`%{connection, providers, usage}`."
  def show(context, now \\ DateTime.utc_now()) do
    {:ok, usage} = Channels.usage(context, nil, SendThroughChannel.env(context, now))

    %{
      connection: context |> Channels.connection() |> Channels.public_connection(),
      providers: Channels.provider_catalog(),
      usage: usage
    }
  end

  @doc "Saves the connection, then checks it: `{:ok, %{connection, check}}`."
  def save(context, params, now \\ DateTime.utc_now()) do
    attrs =
      [
        :provider,
        :account_mode,
        :account_id,
        :secret,
        :webhook_secret,
        :base_url,
        :sms_sender,
        :viber_sender,
        :whatsapp_sender,
        :channels,
        :channel_order,
        :default_country,
        :monthly_budget_cents,
        :quiet_start,
        :quiet_end,
        :rotate_webhook
      ]
      |> Enum.filter(&has?(params, &1))
      |> Map.new(&{&1, param(params, &1)})

    before = Channels.connection(context)

    with {:ok, saved} <- Channels.save_connection(context, attrs, Map.get(context, :user_id)),
         {:ok, check} <- Channels.check_connection(context, now) do
      SendThroughChannel.schedule(context)
      # ADR-860: the plain settings can be put back (never a credential).
      :ok = IntegrationsUndo.offer_connection(before, params, saved)

      {:ok,
       %{
         connection: context |> Channels.connection() |> Channels.public_connection(),
         check: check
       }}
    end
  end

  @doc "«Δοκιμή σύνδεσης» again."
  def check(context, now \\ DateTime.utc_now()) do
    with {:ok, check} <- Channels.check_connection(context, now) do
      {:ok,
       %{
         connection: context |> Channels.connection() |> Channels.public_connection(),
         check: check
       }}
    end
  end

  @doc "The spend of a month (`YYYY-MM`, the box's clock) against the cap."
  def usage(context, params, now \\ DateTime.utc_now()),
    do: Channels.usage(context, param(params, :month), SendThroughChannel.env(context, now))

  def templates(context), do: %{templates: Channels.list_templates(context)}

  def save_template(context, key, params) do
    attrs =
      [:locale, :channel, :body, :provider_template_id, :approval_status, :variable_names]
      |> Map.new(&{&1, param(params, &1)})
      |> Map.reject(fn {_key, value} -> is_nil(value) end)

    before = IntegrationsUndo.template(context, key, attrs[:locale], attrs[:channel])

    with {:ok, row} <- Channels.save_template(context, key, attrs, Map.get(context, :user_id)) do
      # ADR-860: the previous wording (or Palee's) can come back.
      :ok = IntegrationsUndo.offer_template(key, row.locale, row.channel, before, row)
      {:ok, row}
    end
  end

  def delete_template(context, key, params) do
    locale = param(params, :locale)
    channel = param(params, :channel)
    before = IntegrationsUndo.template(context, key, locale, channel)
    :ok = Channels.delete_template(context, key, locale, channel)

    # ADR-860: the deleted wording can come back.
    if before,
      do: IntegrationsUndo.offer_template(key, before.locale, before.channel, before, nil)

    :ok
  end

  defp has?(params, key),
    do: Map.has_key?(params, key) or Map.has_key?(params, Atom.to_string(key))

  defp param(params, key) when is_map(params),
    do: Map.get(params, key, Map.get(params, Atom.to_string(key)))
end
