defmodule Palee.Application.Undo.Shop.Perks do
  @moduledoc """
  ADR-860: undo of the partner perks staff run (ADR-191). Every operation
  goes through `Palee.Application.Perks`, so branches, the go-live check,
  the method rules and the version rules hold as on the screen.

    * Created: taken back by deleting the draft (only a perk nobody
      claimed can be deleted) and done again as a new draft with the same
      content. A perk with a partner logo offers nothing: deleting it
      releases the logo photo, which could not come back.
    * Edited: the previous content comes back as one more edit (a claimed
      perk gets one more version; claims keep theirs). Not offered when the
      edit replaced the logo (the old one is released).
    * Published / paused / ended: the opposite step. A first publish goes
      back to draft only while nobody claimed it.
    * Codes added: taken out of the pool again (by their ids), all or none,
      while none of them is claimed. No redo: the partner's codes are
      secrets and never kept in the undo journal.
    * A claim marked used or revoked: open again while it is as the action
      left it (for a revocation, while nobody claimed the perk since).

  Perks tell members nothing when these change (no push, bell or email),
  so none of these offers holds a notice. A deleted perk is not offered
  (`perk.delete` stays pending): its code pool goes with it and its logo
  is released.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Perks, as: StaffPerks
  alias Palee.Application.UndoOperations
  alias Palee.{Perks, Undo}

  @version_keys ~w(benefit rules redemption terms)

  def reversible_keys do
    %{
      "perk.create" => ~w(perk.discard perk.recreate),
      "perk.update" => ~w(perk.revise),
      "perk.publish" => ~w(perk.unpublish perk.pause perk.publish),
      "perk.pause" => ~w(perk.publish perk.pause),
      "perk.expire" => ~w(perk.reopen perk.expire),
      "perk.codes_add" => ~w(perk.codes_remove),
      "perk.claim_use" => ~w(perk.claim_unuse perk.claim_use),
      "perk.claim_revoke" => ~w(perk.claim_unrevoke perk.claim_revoke)
    }
  end

  # ── Offers (called by `Palee.Application.Perks` on success) ──────────────

  def offer_create(%{logo_media_id: nil} = perk) do
    content = content(perk)

    Undo.offer(%{
      undo: {"perk.discard", %{id: perk.id, expect: content}},
      redo: {"perk.recreate", %{content: content}},
      label: perk.partner_name
    })
  end

  def offer_create(_perk_with_logo), do: :ok

  def offer_update(%{logo_media_id: same} = before, %{logo_media_id: same} = updated) do
    {from, to} = {content(before), content(updated)}

    if from != to do
      Undo.offer(%{
        undo: {"perk.revise", %{id: before.id, to: from, expect: to}},
        redo: {"perk.revise", %{id: before.id, to: to, expect: from}},
        label: updated.partner_name
      })
    end

    :ok
  end

  def offer_update(_before, _updated), do: :ok

  def offer_step(:publish, %{status: "draft"} = perk, updated),
    do: offer_status(perk, updated, "perk.unpublish", "perk.publish")

  def offer_step(:publish, %{status: "paused"} = perk, updated),
    do: offer_status(perk, updated, "perk.pause", "perk.publish")

  def offer_step(:pause, perk, updated),
    do: offer_status(perk, updated, "perk.publish", "perk.pause")

  def offer_step(:expire, %{status: back} = perk, updated) when back in ["published", "paused"],
    do: offer_status(perk, updated, "perk.reopen", "perk.expire")

  def offer_step(_step, _perk, _updated), do: :ok

  defp offer_status(perk, updated, undo_op, redo_op) do
    Undo.offer(%{
      undo: {undo_op, %{id: perk.id, status: perk.status, expect: updated.status}},
      redo: {redo_op, %{id: perk.id, status: updated.status, expect: perk.status}},
      label: perk.partner_name
    })
  end

  def offer_codes(_perk, []), do: :ok

  # Only the ids of the codes are kept: the partner's codes are secrets
  # and never go into the undo journal, so there is no redo (staff paste
  # them again).
  def offer_codes(perk, ids) when is_list(ids) do
    Undo.offer(%{
      undo: {"perk.codes_remove", %{id: perk.id, code_ids: ids}},
      label: perk.partner_name
    })
  end

  def offer_use(perk, claim) do
    Undo.offer(%{
      undo: {"perk.claim_unuse", %{claim_id: claim.id, used_at: claim.used_at}},
      redo: {"perk.claim_use", %{claim_id: claim.id}},
      label: claim_label(perk, claim)
    })
  end

  def offer_revoke(perk, claim) do
    Undo.offer(%{
      undo:
        {"perk.claim_unrevoke",
         %{claim_id: claim.id, revoked_at: claim.revoked_at, claims_count: perk.claims_count}},
      redo: {"perk.claim_revoke", %{claim_id: claim.id}},
      label: claim_label(perk, claim)
    })
  end

  defp claim_label(perk, claim) do
    [perk.partner_name, UndoOperations.person_label(claim.user_id)]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  # ── Operations ───────────────────────────────────────────────────────────

  def run("perk.discard", %{"id" => id, "expect" => expected}, context) do
    with {:ok, perk} <- current(context, id),
         :ok <- expect(perk.status == "draft" and content(perk) == expected) do
      case StaffPerks.delete(context, id) do
        :ok -> {:ok, %{}}
        {:error, :perk_has_claims} -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run("perk.recreate", %{"content" => content}, context) do
    with {:ok, perk} <- StaffPerks.create(context, params(content)),
         do: {:ok, %{"id" => perk.id}}
  end

  def run("perk.revise", %{"id" => id, "to" => to, "expect" => expected}, context) do
    with {:ok, perk} <- current(context, id),
         :ok <- expect(content(perk) == expected),
         {:ok, _perk} <- StaffPerks.update(context, id, params(to, expected)),
         do: {:ok, %{}}
  end

  def run(op, %{"id" => id, "status" => status, "expect" => expected}, context)
      when op in ~w(perk.publish perk.pause perk.expire perk.unpublish perk.reopen) do
    with {:ok, perk} <- current(context, id),
         :ok <- expect(perk.status == expected) do
      context |> step(op, id, status) |> settle()
    end
  end

  def run("perk.codes_remove", %{"id" => id, "code_ids" => ids}, context) do
    context |> StaffPerks.remove_codes(id, ids) |> settle()
  end

  def run("perk.claim_unuse", %{"claim_id" => id, "used_at" => at}, context) do
    with {:ok, at} <- moment(at),
         do: context |> StaffPerks.reopen_claim(id, :used, at) |> settle()
  end

  def run("perk.claim_use", %{"claim_id" => id}, context) do
    with {:ok, claim} <- StaffPerks.mark_used(context, id),
         do: {:ok, %{"used_at" => claim.used_at}}
  end

  def run("perk.claim_unrevoke", %{"claim_id" => id, "revoked_at" => at} = args, context) do
    with {:ok, at} <- moment(at),
         do:
           context
           |> StaffPerks.reopen_claim(id, :revoked, at, args["claims_count"])
           |> settle()
  end

  def run("perk.claim_revoke", %{"claim_id" => id}, context) do
    with {:ok, claim} <- StaffPerks.revoke_claim(context, id),
         %{} = perk <- Perks.get_perk(context, claim.perk_id) || {:error, :not_found},
         do: {:ok, %{"revoked_at" => claim.revoked_at, "claims_count" => perk.claims_count}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp step(context, "perk.publish", id, _status), do: StaffPerks.publish(context, id)
  defp step(context, "perk.pause", id, _status), do: StaffPerks.pause(context, id)
  defp step(context, "perk.expire", id, _status), do: StaffPerks.expire(context, id)
  defp step(context, "perk.unpublish", id, _status), do: StaffPerks.unpublish(context, id)
  defp step(context, "perk.reopen", id, status), do: StaffPerks.reopen(context, id, status)

  # A step or a claim no longer possible means it changed since.
  defp settle({:ok, _done}), do: {:ok, %{}}

  defp settle({:error, reason})
       when reason in [
              :conflict,
              :perk_transition_invalid,
              :perk_has_claims,
              :perk_ended,
              :perk_codes_taken,
              :perk_claim_not_open,
              :perk_claim_already_used
            ],
       do: {:error, :conflict}

  defp settle(error), do: error

  defp current(context, id) do
    case Perks.get_perk(context, id) do
      nil -> {:error, :conflict}
      perk -> {:ok, perk}
    end
  end

  defp moment(at) when is_binary(at) do
    case DateTime.from_iso8601(at) do
      {:ok, at, _offset} -> {:ok, at}
      _invalid -> {:error, :invalid_undo_arguments}
    end
  end

  defp moment(_at), do: {:error, :invalid_undo_arguments}

  # ── Content ──────────────────────────────────────────────────────────────

  @doc """
  What staff edit on a perk, as plain JSON: its fields and the documents of
  its current version. Two reads compare equal when nothing changed.
  """
  def content(perk) do
    version = perk.version

    %{
      "fields" => Map.take(perk, Perks.editable_fields()),
      "benefit" => dump(version && version.benefit),
      "rules" => dump(version && version.rules),
      "redemption" => dump(version && version.redemption),
      "terms" => version && version.terms
    }
    |> Jason.encode!()
    |> Jason.decode!()
  end

  defp dump(nil), do: nil
  defp dump(document), do: Ecto.embedded_dump(document, :json)

  # The use cases read atom keys; every key here came from `content/1`.
  # Against `now`, the version documents go only when one of them changes,
  # so a field edit of a claimed perk makes no new version.
  defp params(content, now \\ %{}) do
    fields = Map.new(content["fields"] || %{}, fn {key, value} -> {atomize(key), value} end)

    if Map.take(content, @version_keys) == Map.take(now, @version_keys) do
      fields
    else
      content
      |> Map.take(@version_keys)
      |> Map.reject(fn {key, value} -> is_nil(value) and key != "terms" end)
      |> Map.new(fn {key, value} -> {atomize(key), atomize_deep(value)} end)
      |> Map.merge(fields)
    end
  end

  defp atomize_deep(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {atomize(key), atomize_deep(value)} end)

  defp atomize_deep(list) when is_list(list), do: Enum.map(list, &atomize_deep/1)
  defp atomize_deep(value), do: value

  defp atomize(key) when is_atom(key), do: key
  defp atomize(key) when is_binary(key), do: String.to_existing_atom(key)
end
