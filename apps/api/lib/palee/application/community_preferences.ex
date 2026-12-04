defmodule Palee.Application.CommunityPreferences do
  @moduledoc "A member's choices about their gym's club (ADR-138): notification level and opt-in channels."

  alias Palee.Application.ClubScope
  alias Palee.Community

  def set_notify_level(context, club_id, level),
    do: Community.set_notify_level(context, club_id, level)

  @doc """
  ADR-1040: the club's staff decide whether people outside it may be tagged
  in its posts (a guest then reads that one post for 30 days).
  """
  def set_guest_mentions(context, club_id, on?) do
    with {:ok, clubs} <- ClubScope.reachable(context),
         %{} = club <- Enum.find(clubs, &(&1.id == club_id)) || {:error, :not_found},
         true <- club.role == "staff" || {:error, :forbidden},
         {:ok, updated} <-
           Community.set_club_guest_mentions(ClubScope.write_context(club, context), club.id, on?) do
      {:ok, %{club_id: updated.id, guest_mentions: updated.guest_mentions}}
    end
  end

  def join_channel(context, channel_id) do
    with {:ok, channel} <- Community.join_channel(context, channel_id),
         do: {:ok, %{channel_id: channel.id, joined: true}}
  end

  def leave_channel(context, channel_id) do
    with {:ok, channel} <- Community.leave_channel(context, channel_id),
         do: {:ok, %{channel_id: channel.id, joined: false}}
  end
end
