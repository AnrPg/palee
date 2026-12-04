defmodule Palee.Application.ClubMembers do
  @moduledoc """
  A club's «Μέλη» tab (ADR-143, board 7 Q1): everyone in the club except the
  viewer and those who chose to keep out of it, coaches first, then by name. A gym club's members are the gym's
  active members; an open club's are its active memberships. Each row says
  whether the viewer follows that person.

  ADR-890/990: a club's `count` follows the «Εμφάνιση αριθμού μελών» setting
  of the business that runs it: `nil` while the business keeps it hidden. A
  gym club's count is the business's member count, and an open club's size
  would give it away just as well, so both hide.

  ADR-1010: the rows give the size away as well, so while the count is hidden
  a reader who is not staff of that business (owner, admin or coach: they
  see the size anyway) gets only the members they follow, and `scope` says
  `"followed"` so the app can say why the list is short or empty. Staff and
  every reader of a business that shows its count get `scope: "all"`.
  """

  alias Palee.Application.{ClubScope, CommunityPeople}
  alias Palee.{Community, Organizations}

  @limit 500

  def list(%{user_id: user_id} = context, club_id, params \\ %{}) do
    with {:ok, club} <- ClubScope.club(context, club_id) do
      staff = Organizations.list_staff(club.organization_id)
      coaches = MapSet.new(staff, & &1.user_id)
      followed = MapSet.new(Community.followed_ids(context, user_id, "user"))
      count_shown? = count_shown?(club)
      scope = scope(count_shown?, MapSet.member?(coaches, user_id))

      ids =
        context
        |> member_ids(club)
        |> List.delete(user_id)
        |> within(scope, followed)

      ids = ids -- Community.hidden_member_ids(ids)
      people = CommunityPeople.by_ids(ids)

      rows =
        ids
        |> Enum.map(&CommunityPeople.person(people, &1))
        |> Enum.filter(&matches?(&1.nickname, params[:q]))
        |> Enum.map(fn person ->
          Map.merge(person, %{
            coach: MapSet.member?(coaches, person.id),
            following: MapSet.member?(followed, person.id)
          })
        end)
        |> Enum.sort_by(&{not &1.coach, String.downcase(&1.nickname || "~")})

      {:ok,
       %{
         club_id: club.id,
         count: if(count_shown?, do: length(rows)),
         scope: scope,
         members: Enum.take(rows, @limit)
       }}
    end
  end

  # Who may see the whole list: everyone when the business shows its size,
  # otherwise only its staff, who see the size on their own screens anyway.
  defp scope(true, _staff?), do: "all"
  defp scope(false, true), do: "all"
  defp scope(false, false), do: "followed"

  defp within(ids, "all", _followed), do: ids
  defp within(ids, "followed", followed), do: Enum.filter(ids, &MapSet.member?(followed, &1))

  @doc """
  Everyone in the club, as the gym says right now: a gym club's members are
  the gym's active members; any other club's are its active memberships.
  Partners (ADR-169) re-checks eligibility with this on every read.
  """
  def member_ids(_context, %{kind: "gym", organization_id: organization_id}),
    do: Organizations.list_active_membership_user_ids(organization_id)

  def member_ids(context, club) do
    context
    |> then(&ClubScope.write_context(club, &1))
    |> Community.club_memberships(club.id, "active")
    |> Enum.map(& &1.user_id)
  end

  defp count_shown?(%{organization_id: organization_id}),
    do: Organizations.member_count_shown?(organization_id)

  defp matches?(_nickname, query) when query in [nil, ""], do: true

  defp matches?(nickname, query),
    do: String.contains?(String.downcase(nickname || ""), String.downcase(String.trim(query)))
end
