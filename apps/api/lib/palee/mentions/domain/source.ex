defmodule Palee.Mentions.Domain.Source do
  @moduledoc """
  The fields that take @mentions and what a mention means in each
  (ADR-1040 §2.1, ANR 2026-12-03: all of them in the first build).

    * `notify`: `:full` (push and card, with a short excerpt), `:no_text`
      (push and card that never show the text: staff notes carry athlete
      data) or `:none` (a link only: bio, private Journal notes).
    * `specials`: the group tags the field accepts (§2.5). `@staff` only
      where everyone reading is staff.
    * `members_informed?`: false where a tagged member must never learn of
      it (a staff note about them: only staff are told).
    * `tenant?`: the source belongs to a box (its mentions carry the box's
      `organization_id`); otherwise it belongs to the author's account.

  Pure.
  """

  @sources %{
    "club_post" => %{notify: :full, specials: ~w(all coaches class), tenant?: true},
    "club_comment" => %{notify: :full, specials: ~w(all coaches), tenant?: true},
    "profile_post" => %{notify: :full, specials: [], tenant?: false},
    "profile_comment" => %{notify: :full, specials: [], tenant?: false},
    "event" => %{notify: :full, specials: ~w(all coaches), tenant?: true},
    "bio" => %{notify: :none, specials: [], tenant?: false},
    "journal_note" => %{notify: :none, specials: [], tenant?: false},
    "group_message" => %{notify: :full, specials: ~w(all coaches class), tenant?: true},
    "staff_message" => %{notify: :full, specials: ~w(all coaches staff), tenant?: true},
    "staff_note" => %{
      notify: :no_text,
      specials: ~w(coaches staff),
      tenant?: true,
      members_informed?: false
    }
  }

  @kinds Map.keys(@sources) |> Enum.sort()

  @type kind :: String.t()

  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @spec valid?(term()) :: boolean()
  def valid?(kind), do: is_binary(kind) and Map.has_key?(@sources, kind)

  @spec notify(kind()) :: :full | :no_text | :none
  def notify(kind), do: fetch!(kind).notify

  @spec specials(kind()) :: [String.t()]
  def specials(kind), do: fetch!(kind).specials

  @spec special_allowed?(kind(), String.t()) :: boolean()
  def special_allowed?(kind, special), do: special in specials(kind)

  @spec tenant?(kind()) :: boolean()
  def tenant?(kind), do: fetch!(kind).tenant?

  @doc "Whether a tagged member (not staff) is told about the mention."
  @spec members_informed?(kind()) :: boolean()
  def members_informed?(kind), do: Map.get(fetch!(kind), :members_informed?, true)

  @doc "Whether the excerpt of the text may travel in the notification."
  @spec excerpt?(kind()) :: boolean()
  def excerpt?(kind), do: notify(kind) == :full

  defp fetch!(kind), do: Map.fetch!(@sources, kind)
end
