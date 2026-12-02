defmodule Palee.Application.GetCravingHistory do
  @moduledoc """
  «Ιστορικό λιγούρας» (ADR-970): the member's own cravings, newest first, a
  page at a time, optionally only the open, resisted or off-plan ones. The
  first page can carry the summary line of a local-date period the client
  names (`summary_from`..`summary_to`, e.g. the last 30 days). One craving
  can be read on its own, for the «Πώς πήγε;» push and the craving's card.
  Reading needs no consent (ADR-159 §7).
  """

  alias Palee.Application.WellnessInput
  alias Palee.Journal.Domain.FeedCursor
  alias Palee.Wellness

  @kind "craving"

  def call(%{user_id: user_id} = context, params) do
    with {:ok, filter} <- Wellness.craving_history_filter(WellnessInput.param(params, "filter")),
         limit when is_integer(limit) <-
           Wellness.craving_history_limit(WellnessInput.param(params, "limit")),
         {:ok, cursor} <- cursor(WellnessInput.param(params, "cursor")),
         {:ok, window} <- window(params, cursor) do
      Wellness.with_context(context, fn ->
        cravings =
          Wellness.list_craving_history(
            user_id,
            FeedCursor.bound(@kind, cursor),
            limit + 1,
            filter
          )

        {page, more} = Enum.split(cravings, limit)

        {:ok,
         %{
           cravings: page,
           next_cursor: next_cursor(page, more),
           summary: summary(user_id, window)
         }}
      end)
    end
  end

  def get(%{user_id: user_id} = context, id) do
    Wellness.with_context(context, fn ->
      case Wellness.get_craving(id, user_id) do
        nil -> {:error, :not_found}
        craving -> {:ok, craving}
      end
    end)
  end

  defp cursor(raw) do
    case FeedCursor.decode(raw) do
      {:ok, %{kind: @kind}} = ok -> ok
      {:ok, nil} = ok -> ok
      _other -> {:error, :invalid_cursor}
    end
  end

  # Only the first page carries the summary, and only when asked for.
  defp window(_params, %{}), do: {:ok, nil}

  defp window(params, nil) do
    case {WellnessInput.param(params, "summary_from"), WellnessInput.param(params, "summary_to")} do
      {nil, nil} ->
        {:ok, nil}

      {from, to} ->
        with {:ok, from, to} <- Wellness.parse_window(from, to), do: {:ok, {from, to}}
    end
  end

  defp summary(_user_id, nil), do: nil

  defp summary(user_id, {from, to}),
    do:
      Map.merge(Wellness.craving_summary(Wellness.list_cravings(user_id, from, to)), %{
        from: from,
        to: to
      })

  defp next_cursor(_page, []), do: nil

  defp next_cursor(page, _more) do
    last = List.last(page)
    FeedCursor.encode(%{occurred_at: last.occurred_at, kind: @kind, id: last.id})
  end
end
