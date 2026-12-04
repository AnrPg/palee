defmodule Palee.Mentions do
  @moduledoc """
  @mentions (ADR-1040): tokens in a text, who may tag whom, and the stored
  mentions behind notifications, «Αφαίρεση tag» and «Με αναφέρουν».

  The only entry point for the interface and application layers: they never
  reach the domain modules or the store directly. Store calls run in the
  session given: a box's texts in the box's scope (`%{organization_id:,
  user_id:}`), a person's texts and the tagged person's own rows in the
  person's (`%{user_id:}`).
  """

  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Mentions.Domain.{Diff, Policy, Source, Token}
  alias Palee.Mentions.PlatformSetting

  defp store, do: Application.fetch_env!(:palee, :mention_store)

  # Tokens and rules (pure) ---------------------------------------------------

  defdelegate parse(text), to: Token
  defdelegate plain_text(text, names), to: Token
  defdelegate replace_tokens(text, label), to: Token, as: :replace
  defdelegate format_token(kind, id), to: Token, as: :format
  defdelegate display_length(text), to: Token
  defdelegate source_kinds(), to: Source, as: :kinds
  defdelegate valid_source?(kind), to: Source, as: :valid?
  defdelegate tenant_source?(kind), to: Source, as: :tenant?
  defdelegate notify_mode(kind), to: Source, as: :notify
  defdelegate specials_for(kind), to: Source, as: :specials
  defdelegate members_informed?(kind), to: Source
  defdelegate excerpt?(kind), to: Source
  defdelegate diff(next, stored), to: Diff, as: :between
  defdelegate check(all, added, facts), to: Policy
  defdelegate recipients(user_ids, facts), to: Policy
  defdelegate push_for_all?(last_all_at, now), to: Policy
  defdelegate over_hourly_limit?(count, limit), to: Policy
  defdelegate mention_policies(), to: Policy
  defdelegate default_mention_policy(), to: Policy
  defdelegate valid_mention_policy?(value), to: Policy

  # Stored mentions ------------------------------------------------------------

  def list_for_source(context, kind, source_id),
    do: run(context, fn -> store().list_for_source(kind, source_id) end)

  def insert(context, attrs), do: run(context, fn -> store().insert(attrs) end)
  def delete_ids(context, ids), do: run(context, fn -> store().delete_ids(ids) end)

  def delete_for_source(context, kind, source_id),
    do: run(context, fn -> store().delete_for_source(kind, source_id) end)

  @doc "The ids of the person's own active tags in one text (their own session)."
  def mine_in_source(user_id, kind, source_id),
    do: run(%{user_id: user_id}, fn -> store().mine_in_source(user_id, kind, source_id) end)

  @doc "The person's own active tags in box texts of `kinds` since `since` (guest view)."
  def tags_of_since(user_id, kinds, since),
    do: run(%{user_id: user_id}, fn -> store().tags_of_since(user_id, kinds, since) end)

  @doc "«Με αναφέρουν»: ids of the club and profile posts a person is tagged in."
  def tagged_posts(person_id, before, limit), do: store().tagged_posts(person_id, before, limit)

  @doc "«Αφαίρεση tag» in the tagged person's own session; the text it was in, or nil."
  def untag(user_id, mention_id),
    do: run(%{user_id: user_id}, fn -> store().untag(mention_id) end)

  @doc """
  Tokens their people removed, by text id, for anyone reading the texts
  (signed in or not: the database function answers only this).
  """
  def removed_tokens(kind, source_ids), do: store().removed_tokens(kind, source_ids)

  @doc "Of these people, those who admit a tag from `user_id` (blocks and their setting)."
  def admitting(user_id, ids),
    do: run(%{user_id: user_id}, fn -> store().admitting(ids) end)

  def all_written_since(user_id, since),
    do: run(%{user_id: user_id}, fn -> store().all_written_since(user_id, since) end)

  def mentions_of_me(user_id, kinds, before, limit),
    do: run(%{user_id: user_id}, fn -> store().mentions_of_me(user_id, kinds, before, limit) end)

  # The Palee team's limits (platform data, no session) ------------------------

  @doc "The limits in force: the Palee team's row, or the defaults."
  @spec limits() :: %{
          max_per_text: pos_integer(),
          all_daily_limit: non_neg_integer(),
          hourly_notifications: pos_integer()
        }
  def limits do
    case store().get_platform_setting() do
      %PlatformSetting{} = setting ->
        Map.take(setting, [:max_per_text, :all_daily_limit, :hourly_notifications])

      nil ->
        PlatformSetting.defaults()
    end
  end

  def put_limits(attrs), do: store().put_platform_setting(attrs)

  # Tenant data (ADR-117) ------------------------------------------------------

  def tenant_data_policy, do: Palee.Mentions.Domain.TenantDataPolicy.policy()

  def tenant_data_inventory(context),
    do: Palee.TenantData.TableStore.inventory(tenant_data_policy(), context)

  def export_tenant_data(context, mode \\ :full),
    do: Palee.TenantData.TableStore.export(tenant_data_policy(), context, mode)

  def purge_tenant_data(context),
    do: Palee.TenantData.TableStore.purge(tenant_data_policy(), context)

  defp run(context, fun) do
    case RepoContext.run(context, fun) do
      {:error, :missing_ownership_scope} = error -> error
      result -> result
    end
  end
end
