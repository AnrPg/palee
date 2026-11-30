defmodule PaleeWeb.Undo.ShopPerksUndoTest do
  @moduledoc """
  ADR-860: partner perks (ADR-191) created, edited, published, paused,
  ended, topped up with codes, and claims marked used or revoked are undone
  and redone through `Palee.Application.Perks`; a change in between (a
  claim, another edit) refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  import Ecto.Query

  alias Palee.{Organizations, Repo}

  setup %{conn: conn} do
    {:ok, organization} =
      Organizations.create_organization(%{
        name: "Undo Perks #{System.unique_integer([:positive])}"
      })

    person = fn role ->
      user = user_fixture()

      {:ok, _membership} =
        Organizations.add_membership(%{
          organization_id: organization.id,
          user_id: user.id,
          role: role,
          status: :active,
          joined_at: DateTime.utc_now()
        })

      user
    end

    %{
      owner: put_bearer_token(conn, person.(:owner)),
      other: put_bearer_token(conn, person.(:admin)),
      member: put_bearer_token(conn, person.(:member)),
      second: put_bearer_token(conn, person.(:member)),
      organization_id: organization.id,
      admin: "/api/org/#{organization.slug}/admin",
      staff: "/api/org/#{organization.slug}/staff"
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp offered(conn) do
    [value] = get_resp_header(conn, "x-palee-undo")
    value |> URI.decode() |> Jason.decode!()
  end

  defp undo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(status)

  defp redo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(status)

  defp create!(ctx, attrs \\ %{}) do
    conn =
      send_json(
        ctx.owner,
        :post,
        "#{ctx.admin}/perks",
        Map.merge(
          %{
            partner_name: "SupplementsX",
            benefit: %{type: "percent", percent: 10},
            redemption: %{shared_code: "coach nikos"},
            terms: "Μία φορά ανά αγορά."
          },
          attrs
        )
      )

    {json_response(conn, 201)["perk"], conn}
  end

  defp perk(ctx, id), do: ctx.owner |> recycle() |> get("#{ctx.admin}/perks/#{id}")

  defp perk!(ctx, id), do: ctx |> perk(id) |> json_response(200) |> Map.fetch!("perk")

  defp list(ctx),
    do:
      ctx.owner
      |> recycle()
      |> get("#{ctx.admin}/perks")
      |> json_response(200)
      |> Map.fetch!("perks")

  defp step!(ctx, id, step),
    do: ctx.owner |> send_json(:post, "#{ctx.admin}/perks/#{id}/#{step}")

  defp claim!(ctx, perk),
    do:
      ctx.member
      |> send_json(:post, "/api/me/perks/#{perk["id"]}/claim")
      |> json_response(200)
      |> Map.fetch!("claim")

  defp claim_status(ctx, perk_id) do
    ctx.owner
    |> recycle()
    |> get("#{ctx.admin}/perks/#{perk_id}/claims")
    |> json_response(200)
    |> Map.fetch!("claims")
    |> hd()
    |> Map.fetch!("status")
  end

  test "a new perk is deleted by the undo and comes back as a new draft by the redo", ctx do
    {perk, conn} = create!(ctx)
    assert %{"action" => "perk.create", "label" => "SupplementsX"} = offered(conn)

    undo(ctx)
    assert json_response(perk(ctx, perk["id"]), 404)

    redo(ctx)

    assert [%{"partner_name" => "SupplementsX", "status" => "draft", "terms" => terms} = again] =
             list(ctx)

    assert terms == "Μία φορά ανά αγορά."
    assert again["benefit"]["percent"] == 10

    # The undo reaches the re-created one.
    undo(ctx)
    assert list(ctx) == []
  end

  test "an edit comes back; someone else's edit in between refuses it", ctx do
    {perk, _conn} = create!(ctx)
    path = "#{ctx.admin}/perks/#{perk["id"]}"

    conn =
      send_json(ctx.owner, :patch, path, %{
        partner_name: "SupplementsY",
        benefit: %{type: "percent", percent: 20}
      })

    assert json_response(conn, 200)
    assert %{"action" => "perk.update", "label" => "SupplementsY"} = offered(conn)

    undo(ctx)

    assert %{"partner_name" => "SupplementsX", "benefit" => %{"percent" => 10}} =
             perk!(ctx, perk["id"])

    redo(ctx)

    assert %{"partner_name" => "SupplementsY", "benefit" => %{"percent" => 20}} =
             perk!(ctx, perk["id"])

    send_json(ctx.owner, :patch, path, %{partner_name: "Z1"}) |> json_response(200)
    send_json(ctx.other, :patch, path, %{partner_name: "Z2"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert perk!(ctx, perk["id"])["partner_name"] == "Z2"
  end

  test "publish, pause and end are undone by the opposite step", ctx do
    {perk, _conn} = create!(ctx)
    id = perk["id"]

    conn = step!(ctx, id, "publish")
    assert %{"action" => "perk.publish"} = offered(conn)
    undo(ctx)
    assert perk!(ctx, id)["status"] == "draft"
    redo(ctx)
    assert perk!(ctx, id)["status"] == "published"

    step!(ctx, id, "pause") |> json_response(200)
    undo(ctx)
    assert perk!(ctx, id)["status"] == "published"
    redo(ctx)
    assert perk!(ctx, id)["status"] == "paused"

    # Published again from paused: undone by pausing.
    step!(ctx, id, "publish") |> json_response(200)
    undo(ctx)
    assert perk!(ctx, id)["status"] == "paused"
    redo(ctx)

    step!(ctx, id, "expire") |> json_response(200)
    undo(ctx)
    assert perk!(ctx, id)["status"] == "published"
    redo(ctx)
    assert perk!(ctx, id)["status"] == "expired"
  end

  test "a first publish someone claimed meanwhile cannot go back to draft", ctx do
    {perk, _conn} = create!(ctx)
    step!(ctx, perk["id"], "publish") |> json_response(200)
    claim!(ctx, perk)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert perk!(ctx, perk["id"])["status"] == "published"
  end

  test "codes added leave the pool again, unless one was claimed", ctx do
    {perk, _conn} =
      create!(ctx, %{redemption_method: "code_pool", redemption: %{low_pool_threshold: 1}})

    codes = "#{ctx.admin}/perks/#{perk["id"]}/codes"
    conn = send_json(ctx.owner, :post, codes, %{codes: ["abc-1", "abc-2"]})
    assert %{"added" => 2} = body = json_response(conn, 200)
    refute Map.has_key?(body, "codes")
    assert %{"action" => "perk.codes_add"} = offered(conn)

    # Only the codes' ids are kept, never the partner's codes themselves.
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", ctx.organization_id])

    [entry] =
      Repo.all(
        from e in "undo_entries",
          where: e.action == "perk.codes_add",
          select: %{undo: e.undo_args, redo: e.redo_op}
      )

    refute inspect(entry) =~ "ABC-1"
    assert entry.redo == nil

    undo(ctx)
    assert perk!(ctx, perk["id"])["codes"]["total"] == 0
    send_json(ctx.owner, :post, codes, %{codes: ["abc-1", "abc-2"]}) |> json_response(200)
    assert perk!(ctx, perk["id"])["codes"]["total"] == 2

    step!(ctx, perk["id"], "publish") |> json_response(200)
    send_json(ctx.owner, :post, codes, %{codes: ["abc-3"]}) |> json_response(200)
    # The member takes the oldest free code; the new one stays free.
    claim!(ctx, perk)
    undo(ctx)
    assert perk!(ctx, perk["id"])["codes"]["total"] == 2
  end

  test "a claim marked used, or revoked, is open again; redone, it is used or revoked again",
       ctx do
    {perk, _conn} = create!(ctx)
    step!(ctx, perk["id"], "publish") |> json_response(200)
    claim = claim!(ctx, perk)

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/perk-claims/#{claim["id"]}/use")
    assert json_response(conn, 200)
    assert %{"action" => "perk.claim_use"} = offered(conn)

    undo(ctx)
    assert claim_status(ctx, perk["id"]) == "claimed"
    assert perk!(ctx, perk["id"])["uses_count"] == 0
    redo(ctx)
    assert claim_status(ctx, perk["id"]) == "used"
    undo(ctx)

    conn = send_json(ctx.owner, :post, "#{ctx.admin}/perk-claims/#{claim["id"]}/revoke")
    assert %{"action" => "perk.claim_revoke"} = offered(conn)
    undo(ctx)
    assert claim_status(ctx, perk["id"]) == "claimed"
    assert perk!(ctx, perk["id"])["claims_count"] == 1
    redo(ctx)
    assert claim_status(ctx, perk["id"]) == "revoked"
    assert perk!(ctx, perk["id"])["claims_count"] == 0
  end

  test "a revocation is not undone once someone else claimed since, even revoked again", ctx do
    {perk, _conn} = create!(ctx, %{rules: %{limits: %{max_claims: 1}}})
    step!(ctx, perk["id"], "publish") |> json_response(200)
    claim = claim!(ctx, perk)

    ctx.owner
    |> send_json(:post, "#{ctx.admin}/perk-claims/#{claim["id"]}/revoke")
    |> json_response(200)

    # Another member takes the place, and another admin revokes that claim:
    # the count reads the same as after the first revocation.
    second =
      ctx.second
      |> send_json(:post, "/api/me/perks/#{perk["id"]}/claim")
      |> json_response(200)
      |> Map.fetch!("claim")

    ctx.other
    |> send_json(:post, "#{ctx.admin}/perk-claims/#{second["id"]}/revoke")
    |> json_response(200)

    assert perk!(ctx, perk["id"])["claims_count"] == 0
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end
end
