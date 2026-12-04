defmodule Palee.Application.SearchUsers do
  @moduledoc """
  «Βρες άτομο» inside a box (messages, sharing, PR sharing): the box's active
  people matching a name or @handle. A platform vendor searches everyone.

  ADR-1011: the rows must not give away how many clients a box has when it
  hides that number (ADR-890 `show_member_count`), and must not show people
  who chose to keep off member lists («Κοινοποίηση & ορατότητα»). Staff of
  the box (any staff role, ADR-997) see its people on their own screens, so
  their search is unchanged. Everyone else:

  * never finds people hidden from member lists;
  * never gets a role;
  * while the box hides its count: an empty query lists only people they
    follow, a query needs 3 characters and answers at most 8 people.
  """

  alias Palee.{Community, Identity, Identity.Domain.NameSearch, Organizations}

  @limit 20
  @restricted_min_query 3
  @restricted_limit 8

  def restricted_min_query, do: @restricted_min_query

  def call(query) do
    Identity.search_users(query)
  end

  def call(query, tenant_context) do
    query = String.trim(query || "")

    tenant_context
    |> Organizations.list_active_membership_user_ids()
    |> search(query, tenant_context, policy(tenant_context))
  end

  defp policy(context) do
    cond do
      Organizations.staff?(context) -> :staff
      Organizations.member_count_shown?(context.organization_id) -> :visible
      true -> :discreet
    end
  end

  defp search(ids, query, _context, :staff), do: ids |> people(query) |> Enum.take(@limit)

  defp search(ids, query, _context, :visible),
    do: ids |> visible() |> people(query) |> Enum.take(@limit) |> Enum.map(&without_role/1)

  defp search(ids, "", %{user_id: user_id} = context, :discreet) do
    followed = MapSet.new(Community.followed_ids(context, user_id, "user"))

    ids
    |> Enum.filter(&MapSet.member?(followed, &1))
    |> visible()
    |> people("")
    |> Enum.take(@limit)
    |> Enum.map(&without_role/1)
  end

  defp search(ids, query, _context, :discreet) do
    if String.length(query) < @restricted_min_query do
      []
    else
      ids
      |> visible()
      |> people(query)
      |> Enum.take(@restricted_limit)
      |> Enum.map(&without_role/1)
    end
  end

  defp visible(ids), do: ids -- Community.hidden_member_ids(ids)

  defp people(ids, query) do
    ids
    |> Identity.list_by_ids()
    |> filter_query(query)
    |> Enum.sort_by(& &1.nickname)
  end

  defp without_role(user), do: Map.put(user, :role, nil)

  defp filter_query(users, ""), do: users
  defp filter_query(users, query), do: Enum.filter(users, &NameSearch.matches?(&1, query))
end
