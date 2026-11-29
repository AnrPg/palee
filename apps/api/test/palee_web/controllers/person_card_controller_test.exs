defmodule PaleeWeb.PersonCardControllerTest do
  @moduledoc """
  The person card staff see on hover (ANR 2026-11-29): name and photo for
  any staff of the box, everything else only with the caller's rights over
  that person (a coach: own clients only), the debt only with money rights.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Coaching, Organizations}

  setup do
    {:ok, box} = Organizations.create_organization(%{name: "Card Box"})
    owner = user_fixture(%{nickname: "card_owner"})
    coach = user_fixture(%{nickname: "card_coach"})
    member = user_fixture(%{nickname: "card_member"})
    client = user_fixture(%{nickname: "card_client"})
    outsider = user_fixture(%{nickname: "card_outsider"})
    add!(box, owner, [:owner, :coach])
    add!(box, coach, [:coach])
    add!(box, member, [:member])
    add!(box, client, [:member])
    {:ok, _} = Palee.Identity.update_avatar(member.id, "https://media.example/card.jpg")

    {:ok, _} =
      Coaching.start_relationship(%{organization_id: box.id}, %{
        coach_user_id: coach.id,
        client_user_id: client.id,
        origin: "assigned"
      })

    {:ok,
     box: box, owner: owner, coach: coach, member: member, client: client, outsider: outsider}
  end

  defp add!(box, user, roles) do
    {:ok, _membership} =
      Organizations.add_membership(%{
        organization_id: box.id,
        user_id: user.id,
        role: hd(roles),
        roles: roles,
        status: :active,
        joined_at: ~U[2025-03-01 10:00:00Z]
      })
  end

  defp card(viewer, box, person) do
    build_conn()
    |> put_bearer_token(viewer)
    |> get("/api/org/#{box.slug}/admin/users/#{person.id}/card")
  end

  test "the owner sees who they are, roles, member since and contact", %{
    box: box,
    owner: owner,
    member: member
  } do
    body = card(owner, box, member) |> json_response(200)

    assert body["person"]["nickname"] == "card_member"
    assert body["person"]["avatar_url"] == "https://media.example/card.jpg"
    assert body["directory"]["roles"] == ["member"]
    assert body["directory"]["member_since"] =~ "2025-03-01"
    assert body["directory"]["last_visit_at"] == nil
    assert body["contact"]["email"] == member.email
    assert body["finance_access"] == true
  end

  test "a coach sees their own client's details, and only the name and photo of others", %{
    box: box,
    coach: coach,
    member: member,
    client: client
  } do
    other = card(coach, box, member) |> json_response(200)
    assert other["person"]["avatar_url"] == "https://media.example/card.jpg"
    assert other["directory"] == nil
    assert other["membership"] == nil
    assert other["contact"] == nil
    assert other["finance_access"] == false

    own = card(coach, box, client) |> json_response(200)
    assert own["directory"]["roles"] == ["member"]
    # Contact details stay with the owners and admins.
    assert own["contact"] == nil
  end

  test "someone who is not a person of the box has no card", %{
    box: box,
    owner: owner,
    outsider: outsider
  } do
    assert card(owner, box, outsider) |> json_response(404)
  end
end
