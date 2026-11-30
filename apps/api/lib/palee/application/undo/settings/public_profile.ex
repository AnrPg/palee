defmodule Palee.Application.Undo.Settings.PublicProfile do
  @moduledoc """
  ADR-860: undo of the gym's public profile (ADR-142): an edit of the draft,
  the first «Δημοσίευση» and «Απόσυρση».

  * An edit that dropped a photo offers nothing: the photo is deleted at
    once (ADR-148) and cannot come back.
  * Publishing a page that was hidden is undone by hiding it again; a
    republish (the old page replaced) offers nothing: no service brings an
    older published page back.
  * Hiding a page is undone by publishing it again, only when the draft was
    the page visitors saw (else publishing would show something else).
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{BoxPublicProfile, PublishBoxPublicProfile, UpdateBoxPublicProfile}
  alias Palee.Application.Undo.Settings.Fields
  alias Palee.{Organizations, Undo}

  @fields ~w(about disciplines languages audiences amenities services photo_ids cover_photo_id coach_ids)

  def reversible_keys do
    %{
      "public_profile.update" => ~w(public_profile.restore),
      "public_profile.publish" => ~w(public_profile.unpublish public_profile.publish),
      "public_profile.unpublish" => ~w(public_profile.publish public_profile.unpublish)
    }
  end

  # ── Offers ──────────────────────────────────────────────────────────────

  @doc "The draft's fields the edit changed, unless it created the profile or dropped a photo."
  def offer_update(nil, _profile), do: :ok

  def offer_update(before, profile) do
    if BoxPublicProfile.media_ids(before) -- BoxPublicProfile.media_ids(profile) == [],
      do:
        Fields.offer(
          "public_profile.restore",
          %{},
          Fields.changed(view(before), view(profile), @fields),
          nil
        ),
      else: :ok
  end

  @doc "A page published from hidden can be hidden again."
  def offer_publish(%{published_at: nil}, profile) do
    snapshot = Fields.plain(profile.published_snapshot)

    Undo.offer(%{
      undo: {"public_profile.unpublish", %{"snapshot" => snapshot}},
      redo: {"public_profile.publish", %{"snapshot" => snapshot}}
    })
  end

  def offer_publish(_before, _profile), do: :ok

  @doc "A hidden page can be published again when the draft is what visitors saw."
  def offer_unpublish(%{published_at: %DateTime{}} = before) do
    snapshot = Fields.plain(before.published_snapshot)

    if draft(before) == snapshot do
      Undo.offer(%{
        undo: {"public_profile.publish", %{"snapshot" => snapshot}},
        redo: {"public_profile.unpublish", %{"snapshot" => snapshot}}
      })
    else
      :ok
    end
  end

  def offer_unpublish(_before), do: :ok

  # ── Operations ──────────────────────────────────────────────────────────

  def run("public_profile.restore", %{"set" => set, "expect" => expected}, context) do
    profile = Organizations.get_public_profile(context)

    with :ok <- expect(not is_nil(profile) and Fields.reads?(view(profile), expected)) do
      case UpdateBoxPublicProfile.call(context, set) do
        {:ok, _profile} -> {:ok, %{}}
        # A photo the edit added and the undo dropped is gone (ADR-148).
        {:error, :invalid_media} -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run("public_profile.unpublish", %{"snapshot" => snapshot}, context) do
    profile = Organizations.get_public_profile(context)

    with :ok <-
           expect(published?(profile) and Fields.plain(profile.published_snapshot) == snapshot),
         {:ok, _profile} <- PublishBoxPublicProfile.unpublish(context),
         do: {:ok, %{}}
  end

  def run("public_profile.publish", %{"snapshot" => snapshot}, context) do
    profile = Organizations.get_public_profile(context)

    with :ok <-
           expect(not is_nil(profile) and not published?(profile) and draft(profile) == snapshot),
         {:ok, _profile} <- PublishBoxPublicProfile.publish(context),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp published?(profile), do: match?(%{published_at: %DateTime{}}, profile)

  defp view(profile), do: Fields.view(profile, Enum.map(@fields, &String.to_existing_atom/1))

  # The page publishing would show now.
  defp draft(profile), do: profile |> BoxPublicProfile.snapshot() |> Fields.plain()
end
