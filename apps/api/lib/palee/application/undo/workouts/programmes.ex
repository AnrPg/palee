defmodule Palee.Application.Undo.Workouts.Programmes do
  @moduledoc """
  ADR-860: undo in the programme studio: archived and restored (each the
  other's undo), an edit of the draft or the shop page (the values before
  come back, if nobody changed them since), and a review hidden or shown.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [allowed: 2, offer: 3]

  alias Palee.Application.Programmes.Studio
  alias Palee.Application.UndoOperations
  alias Palee.Programmes
  alias Palee.Programmes.Programme

  @editable Enum.map(Programme.editable_fields(), &Atom.to_string/1)
  @changed [:programme_archived, :programme_workout_unavailable]

  @impl true
  def reversible_keys do
    %{
      "programme.archive" => ~w(programme.restore programme.archive),
      "programme.restore" => ~w(programme.archive programme.restore),
      "programme.update" => ~w(programme.update),
      "programme.review_moderate" => ~w(programme.review_moderate)
    }
  end

  # ── Offers (from the routes' controller actions) ──────────────────────────

  @doc "The programme as stored now (`nil` when unknown), before a change."
  def before(context, id), do: Programmes.get_programme(context, id)

  # The version it was archived or restored at: a programme archived and
  # published again as a new version since is a change, never taken back.
  def offer_archived(context, %{id: id}), do: offer_step(context, id, "restore", "archive")
  def offer_restored(context, %{id: id}), do: offer_step(context, id, "archive", "restore")

  defp offer_step(context, id, undo, redo) do
    with %{} = programme <- Programmes.get_programme(context, id) do
      args = %{id: id, version_id: programme.current_version_id}
      offer({"programme." <> undo, args}, {"programme." <> redo, args}, programme.title)
    end

    :ok
  end

  def offer_updated(nil, _context, _params), do: :ok

  def offer_updated(before, context, params) do
    keys = params |> Map.keys() |> Enum.map(&to_string/1) |> Enum.filter(&(&1 in @editable))

    with %{} = now <- Programmes.get_programme(context, before.id) do
      was = values(before, keys)
      is = values(now, keys)

      unless was == is do
        offer(
          {"programme.update", %{id: now.id, fields: was, expect: is}},
          {"programme.update", %{id: now.id, fields: is, expect: was}},
          now.title
        )
      end
    end

    :ok
  end

  @doc "The review as stored now (`nil` when unknown), before moderation."
  def review(context, id), do: Programmes.get_review(context, id)

  def offer_moderated(nil, _context), do: :ok

  def offer_moderated(before, context) do
    with %{} = now <- Programmes.get_review(context, before.id) do
      was = moderation(before)
      is = moderation(now)

      unless was == is do
        offer(
          {"programme.review_moderate", Map.merge(was, %{id: now.id, expect: is})},
          {"programme.review_moderate", Map.merge(is, %{id: now.id, expect: was})},
          UndoOperations.person_label(now.user_id)
        )
      end
    end

    :ok
  end

  # ── Operations ────────────────────────────────────────────────────────────

  @impl true
  def run("programme.archive", %{"id" => id} = args, context) do
    with {:ok, programme} <- programme(context, id, [:manage_packages]),
         :ok <- expect(programme.status == "published" and same_version?(programme, args)),
         {:ok, _programme} <- Studio.archive(context, id),
         do: {:ok, %{}}
  end

  def run("programme.restore", %{"id" => id} = args, context) do
    with {:ok, programme} <- programme(context, id, [:manage_packages]),
         :ok <- expect(programme.status == "archived" and same_version?(programme, args)),
         {:ok, _programme} <- Studio.restore(context, id),
         do: {:ok, %{}}
  end

  def run("programme.update", %{"id" => id, "fields" => fields, "expect" => expected}, context) do
    keys = expected |> Map.keys() |> Enum.filter(&(&1 in @editable))

    with {:ok, programme} <- programme(context, id, [:manage_workouts]),
         :ok <- expect(values(programme, keys) == Map.take(expected, keys)) do
      # Archived since, or a WOD of the draft no longer published: changed.
      case Studio.update(context, id, atomized(fields)) do
        {:ok, _programme} -> {:ok, %{}}
        {:error, reason} when reason in @changed -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run("programme.review_moderate", %{"id" => id, "expect" => expected} = args, context) do
    with :ok <- allowed(context, [:manage_packages]),
         %{} = review <- Programmes.get_review(context, id) || {:error, :not_found},
         :ok <- expect(stringified(moderation(review)) == expected),
         {:ok, _review} <- Studio.moderate_review(context, id, reason(args)),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ───────────────────────────────────────────────────────────────

  defp programme(context, id, capabilities) do
    with :ok <- allowed(context, capabilities) do
      case Programmes.get_programme(context, id) do
        nil -> {:error, :not_found}
        programme -> {:ok, programme}
      end
    end
  end

  defp same_version?(programme, %{"version_id" => version_id}),
    do: programme.current_version_id == version_id

  defp same_version?(_programme, _args), do: true

  defp values(programme, keys),
    do: Map.new(keys, &{&1, programme |> Map.get(String.to_existing_atom(&1)) |> plain()})

  # Stored days come back from the journal with string keys.
  defp plain(value), do: value |> Jason.encode!() |> Jason.decode!()

  defp atomized(fields) do
    for {key, value} <- fields,
        key in @editable,
        into: %{},
        do: {String.to_existing_atom(key), value}
  end

  defp moderation(review) do
    hidden? = review.status == "hidden"
    %{hidden: hidden?, hidden_reason: if(hidden?, do: review.hidden_reason)}
  end

  defp reason(%{"hidden" => true, "hidden_reason" => reason}), do: reason
  defp reason(_shown), do: nil

  defp stringified(map), do: Map.new(map, fn {key, value} -> {to_string(key), value} end)
end
