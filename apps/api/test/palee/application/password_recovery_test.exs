defmodule Palee.Application.PasswordRecoveryTest do
  use Palee.DataCase, async: false

  import Palee.AnalyticsHelpers, only: [organization_fixture: 0, add_membership: 3]

  alias Palee.Application.{LoginUser, PasswordRecovery}
  alias Palee.Identity.{PasswordResetLogEntry, PasswordResetRequest}
  alias Palee.Organizations.Vendor
  alias Palee.TestFixtures

  setup do
    person = TestFixtures.user_fixture(%{nickname: "forgetful", email: "forgetful@example.com"})
    vendor = TestFixtures.user_fixture()
    {:ok, _vendor} = Repo.insert(Vendor.changeset(%{user_id: vendor.id}))

    {organization, owner, _context} = organization_fixture()
    add_membership(organization, person, :member)
    desk = TestFixtures.user_fixture()
    add_membership(organization, desk, :front_desk)
    coach_in_box = TestFixtures.user_fixture()
    add_membership(organization, coach_in_box, :coach)

    %{person: person, vendor: vendor, owner: owner, desk: desk, outsider: coach_in_box}
  end

  defp request_id(viewer) do
    [%{id: id}] = PasswordRecovery.inbox(viewer)
    id
  end

  test "a request reaches the vendor and the box's owner and front desk, not other staff", ctx do
    assert :ok = PasswordRecovery.request("@Forgetful")

    for viewer <- [ctx.vendor, ctx.owner, ctx.desk] do
      assert [%{state: :open, person: %{handle: "forgetful", email: "forgetful@example.com"}}] =
               PasswordRecovery.inbox(viewer)
    end

    assert PasswordRecovery.inbox(ctx.outsider) == []
    assert PasswordRecovery.inbox(ctx.person) == []

    # One open request per login; unknown accounts get the same answer.
    assert :ok = PasswordRecovery.request("forgetful@example.com")
    assert :ok = PasswordRecovery.request("nobody@example.com")
    assert length(PasswordRecovery.inbox(ctx.vendor)) == 1
  end

  defp log_lines(id) do
    PasswordResetLogEntry
    |> where([entry], entry.request_id == ^id)
    |> order_by([entry], asc: entry.inserted_at)
    |> Repo.all()
  end

  test "the first opener holds the request; opening it does not take it from them", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.desk)

    assert {:ok, %{state: :mine}} = PasswordRecovery.claim(ctx.desk, id)

    assert [%{state: :taken, claimed_by: %{handle: _}, can_take_over: true}] =
             PasswordRecovery.inbox(ctx.owner)

    assert [%{handling: %{stage: :opened, by: %{user_id: desk_id}}}] =
             PasswordRecovery.inbox(ctx.owner)

    assert desk_id == ctx.desk.id
    assert {:error, :claimed_by_other} = PasswordRecovery.claim(ctx.owner, id)
    assert {:error, :claimed_by_other} = PasswordRecovery.issue_link(ctx.owner, id)
    assert {:error, :claimed_by_other} = PasswordRecovery.claim(ctx.vendor, id)
  end

  describe "take over (ADR-1030)" do
    setup ctx do
      :ok = PasswordRecovery.request("forgetful")
      Map.put(ctx, :id, request_id(ctx.desk))
    end

    test "any handler takes over at once and the previous holder is locked out", ctx do
      {:ok, _} = PasswordRecovery.claim(ctx.desk, ctx.id)

      assert {:ok, %{state: :mine, can_take_over: false}} =
               PasswordRecovery.take_over(ctx.owner, ctx.id, ctx.desk.id)

      assert [%{state: :taken, handling: %{stage: :taken_over, by: by, previous: previous}}] =
               PasswordRecovery.inbox(ctx.desk)

      assert by.user_id == ctx.owner.id
      assert previous.user_id == ctx.desk.id

      # The old holder can no longer act on it.
      assert {:error, :claimed_by_other} = PasswordRecovery.issue_link(ctx.desk, ctx.id)
      assert {:error, :claimed_by_other} = PasswordRecovery.close(ctx.desk, ctx.id, :rejected)
      assert {:error, :not_claimed} = PasswordRecovery.release(ctx.desk, ctx.id)

      [line] = ctx.id |> log_lines() |> Enum.filter(&(&1.event == "taken_over"))
      assert line.handler_user_id == ctx.owner.id
      assert line.previous_handler_user_id == ctx.desk.id
      assert line.previous_handler_handle == ctx.desk.handle
    end

    test "a link already out keeps working until the new holder sends another", ctx do
      {:ok, %{token: old}} = PasswordRecovery.issue_link(ctx.desk, ctx.id)

      assert [%{state: :link_sent, can_take_over: true, handling: %{stage: :link_sent}}] =
               PasswordRecovery.inbox(ctx.owner)

      assert {:ok, %{state: :link_sent}} = PasswordRecovery.take_over(ctx.owner, ctx.id)
      assert {:ok, _} = PasswordRecovery.inspect_link(old)

      {:ok, %{token: new}} = PasswordRecovery.issue_link(ctx.owner, ctx.id)
      assert {:error, :invalid_reset_link} = PasswordRecovery.inspect_link(old)
      assert {:ok, _} = PasswordRecovery.inspect_link(new)

      assert [%{handling: %{stage: :link_regenerated, by: by, previous: previous}}] =
               PasswordRecovery.inbox(ctx.desk)

      assert by.user_id == ctx.owner.id
      assert previous.user_id == ctx.desk.id
    end

    test "a request that changed hands since the viewer looked is not taken", ctx do
      {:ok, _} = PasswordRecovery.claim(ctx.desk, ctx.id)
      {:ok, _} = PasswordRecovery.take_over(ctx.vendor, ctx.id, ctx.desk.id)

      assert {:error, :holder_changed} =
               PasswordRecovery.take_over(ctx.owner, ctx.id, ctx.desk.id)

      assert {:ok, %{state: :mine}} =
               PasswordRecovery.take_over(ctx.owner, ctx.id, ctx.vendor.id)
    end

    test "racing take-overs leave exactly one holder", ctx do
      {:ok, _} = PasswordRecovery.claim(ctx.desk, ctx.id)

      results =
        [ctx.owner, ctx.vendor]
        |> Enum.map(&Task.async(fn -> PasswordRecovery.take_over(&1, ctx.id, ctx.desk.id) end))
        |> Enum.map(&Task.await/1)

      assert Enum.count(results, &match?({:ok, %{state: :mine}}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, :holder_changed})) == 1
    end

    test "taking over a request nobody holds just opens it", ctx do
      assert {:ok, %{state: :mine}} = PasswordRecovery.take_over(ctx.owner, ctx.id)
      events = ctx.id |> log_lines() |> Enum.map(& &1.event)
      assert "claimed" in events
      refute "taken_over" in events
    end
  end

  test "an idle claim lapses after 30 minutes", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.desk)
    now = DateTime.utc_now()

    {:ok, _entry} = PasswordRecovery.claim(ctx.desk, id, now)
    later = DateTime.add(now, 31 * 60, :second)
    assert {:ok, %{state: :mine}} = PasswordRecovery.claim(ctx.owner, id, later)
  end

  test "a reset link sets a new password once and signs the person out", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.owner)

    assert {:ok, %{token: token, email: "forgetful@example.com"}} =
             PasswordRecovery.issue_link(ctx.owner, id)

    assert [%{state: :link_sent}] = PasswordRecovery.inbox(ctx.desk)
    assert {:error, :weak_password} = PasswordRecovery.complete(token, "abc")
    assert :ok = PasswordRecovery.complete(token, "new pass")
    assert {:error, :invalid_reset_link} = PasswordRecovery.complete(token, "other pass")

    assert {:ok, _session} = LoginUser.call(%{identifier: "forgetful", password: "new pass"})
    assert PasswordRecovery.inbox(ctx.vendor) == []

    assert %{closed_outcome: "completed", link_token_hash: nil} =
             Repo.get(PasswordResetRequest, id)

    events = Repo.all(PasswordResetLogEntry) |> Enum.map(& &1.event)
    assert "requested" in events and "link_issued" in events and "completed" in events
  end

  test "an expired link shows as expired, can be re-sent or dismissed", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.owner)
    now = DateTime.utc_now()
    {:ok, %{token: token}} = PasswordRecovery.issue_link(ctx.owner, id, now)

    later = DateTime.add(now, 25 * 3600, :second)
    assert [%{state: :expired}] = PasswordRecovery.inbox(ctx.desk, later)
    assert {:error, :expired_reset_link} = PasswordRecovery.complete(token, "new pass", later)

    assert {:ok, %{token: _new}} = PasswordRecovery.issue_link(ctx.desk, id, later)
    assert :ok = PasswordRecovery.close(ctx.desk, id, :dismissed, later)
    assert PasswordRecovery.inbox(ctx.vendor) == []

    # Closed, not deleted: the log still opens it.
    assert {:ok, %{state: :closed, closed: %{outcome: "dismissed"}, reopenable: true}} =
             PasswordRecovery.get(ctx.vendor, id, later)
  end

  test "archiving takes a request out of the handler's own list only, and reopen brings it back",
       ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.owner)

    assert :ok = PasswordRecovery.archive(ctx.owner, id)
    assert PasswordRecovery.inbox(ctx.owner) == []
    assert [%{id: ^id, archived: true, reopenable: true}] = PasswordRecovery.archived(ctx.owner)
    assert [_request] = PasswordRecovery.inbox(ctx.desk)
    assert {:error, :not_found} = PasswordRecovery.archive(ctx.outsider, id)

    assert {:ok, %{archived: true}} = PasswordRecovery.get(ctx.owner, id)
    assert {:ok, %{archived: false}} = PasswordRecovery.reopen(ctx.owner, id)
    assert [%{id: ^id}] = PasswordRecovery.inbox(ctx.owner)
    assert PasswordRecovery.archived(ctx.owner) == []

    events = id |> log_lines() |> Enum.map(& &1.event)
    assert "archived" in events and "reopened" in events
  end

  test "a rejected request reopens as new; a completed one never does", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.owner)
    {:ok, _} = PasswordRecovery.claim(ctx.owner, id)
    :ok = PasswordRecovery.close(ctx.owner, id, :rejected)
    assert PasswordRecovery.inbox(ctx.desk) == []

    assert {:ok, %{state: :open, closed: nil}} = PasswordRecovery.reopen(ctx.vendor, id)
    assert [%{id: ^id, state: :open}] = PasswordRecovery.inbox(ctx.desk)

    {:ok, %{token: token}} = PasswordRecovery.issue_link(ctx.desk, id)
    :ok = PasswordRecovery.complete(token, "new pass")
    assert {:error, :cannot_reopen} = PasswordRecovery.reopen(ctx.vendor, id)

    assert {:ok, %{state: :closed, closed: %{outcome: "completed"}, history: history}} =
             PasswordRecovery.get(ctx.vendor, id)

    assert Enum.map(history, & &1.event) |> Enum.take(1) == ["completed"]
    assert {:ok, detail} = PasswordRecovery.get(ctx.owner, id)
    refute Map.has_key?(detail, :history)
  end

  test "a closed request does not reopen over a newer open one", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.owner)
    {:ok, _} = PasswordRecovery.claim(ctx.owner, id)
    :ok = PasswordRecovery.close(ctx.owner, id, :rejected)

    :ok = PasswordRecovery.request("forgetful")
    assert [%{id: newer}] = PasswordRecovery.inbox(ctx.owner)
    refute newer == id
    assert Repo.aggregate(PasswordResetRequest, :count) == 2
    assert {:error, :already_open} = PasswordRecovery.reopen(ctx.vendor, id)
  end

  test "every line of the log names its request", ctx do
    :ok = PasswordRecovery.request("forgetful")
    id = request_id(ctx.owner)
    {:ok, _} = PasswordRecovery.issue_link(ctx.owner, id)

    assert [%{request_id: ^id} | _] = PasswordRecovery.log_entries()
  end

  test "a coach of the person handles the request too", ctx do
    {organization, _owner, _context} = organization_fixture()
    coach = TestFixtures.user_fixture()
    add_membership(organization, coach, :coach)

    Repo.query!(
      """
      INSERT INTO coaching_relationships (id, organization_id, coach_user_id, client_user_id, origin, started_at, inserted_at, updated_at)
      VALUES (gen_random_uuid(), $1, $2, $3, 'assigned', now(), now(), now())
      """,
      [
        Ecto.UUID.dump!(organization.id),
        Ecto.UUID.dump!(coach.id),
        Ecto.UUID.dump!(ctx.person.id)
      ]
    )

    :ok = PasswordRecovery.request("forgetful")
    assert [%{sources: ["coach"]}] = PasswordRecovery.inbox(coach)
  end

  test "recovery codes reset the password without help, once each", ctx do
    assert {:error, :invalid_current_password} =
             PasswordRecovery.generate_codes(ctx.person, "wrong")

    {:ok, [code | _rest] = codes} = PasswordRecovery.generate_codes(ctx.person, "S3cur3P@ss!42")
    assert length(codes) == 10
    assert %{total: 10, unused: 10} = PasswordRecovery.codes_status(ctx.person)

    assert {:error, :invalid_recovery_code} =
             PasswordRecovery.redeem_code("forgetful", "zzzzz-zzzzz", "new pass")

    assert :ok = PasswordRecovery.redeem_code("forgetful", String.upcase(code), "new pass")

    assert {:error, :invalid_recovery_code} =
             PasswordRecovery.redeem_code("forgetful", code, "x pass")

    assert %{unused: 9} = PasswordRecovery.codes_status(ctx.person)
    assert {:ok, _session} = LoginUser.call(%{identifier: "forgetful", password: "new pass"})
  end
end
