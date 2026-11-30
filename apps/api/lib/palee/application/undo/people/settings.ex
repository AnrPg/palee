defmodule Palee.Application.Undo.People.Settings do
  @moduledoc """
  ADR-860: undo of the settings pages of the people area: community
  (who may open member groups), documents (signatures and certificates) and
  review asks. The inverse writes back the fields the save changed, through
  the same use case, as long as they still read as the save left them.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.CommunityGroups
  alias Palee.Application.Documents.DocumentsAdmin
  alias Palee.Application.ReviewAsks.ReviewAskAdmin
  alias Palee.{Community, Documents, Organizations, ReviewAsks}

  @impl true
  def reversible_keys do
    %{
      "community.settings_update" => ~w(community.settings_set),
      "document.settings_update" => ~w(document.settings_set),
      "review_asks.update" => ~w(review_asks.set)
    }
  end

  @doc """
  Offers a settings save: `op` names the inverse, `before` and `after_save`
  are the settings read before and after (maps with atom keys); `fields`
  the ones the page edits. Nothing is offered when nothing changed.
  """
  def offer(op, before, after_save, fields, label) do
    changed = Enum.filter(fields, &(json(Map.get(before, &1)) != json(Map.get(after_save, &1))))

    if changed != [] do
      old = take(before, changed)
      new = take(after_save, changed)

      Palee.Undo.offer(%{
        undo: {op, %{"values" => old, "expect" => new}},
        redo: {op, %{"values" => new, "expect" => old}},
        label: label
      })
    end

    :ok
  end

  @impl true
  def run("community.settings_set", %{"values" => values} = args, context) do
    with :ok <- Organizations.authorize_capability(context, :manage_community),
         :ok <- still(Community.community_settings(context), args["expect"]),
         {:ok, _settings} <-
           CommunityGroups.put_settings(context, atoms(values, [:member_groups])),
         do: {:ok, %{}}
  end

  def run("document.settings_set", %{"values" => values} = args, context) do
    current = Documents.settings(context)

    with :ok <- Organizations.authorize_capability(context, :manage_settings),
         :ok <- still(current, args["expect"]),
         {:ok, _settings} <-
           DocumentsAdmin.save_settings(context, atoms(values, Map.keys(current))),
         do: {:ok, %{}}
  end

  def run("review_asks.set", %{"values" => values} = args, context) do
    with :ok <- Organizations.authorize_capability(context, :manage_settings),
         :ok <- still(ReviewAsks.settings(context), args["expect"]),
         {:ok, _settings} <- ReviewAskAdmin.update(context, values),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp still(current, expected) when is_map(expected) do
    expect(Enum.all?(expected, fn {key, value} -> json(field(current, key)) == value end))
  end

  defp still(_current, _expected), do: {:error, :conflict}

  defp field(current, key) do
    case Enum.find(Map.keys(current), &(to_string(&1) == key)) do
      nil -> nil
      known -> Map.get(current, known)
    end
  end

  # Only fields the page knows turn back into atoms.
  defp atoms(values, known) do
    Map.new(known |> Enum.filter(&Map.has_key?(values, to_string(&1))), fn key ->
      {key, Map.fetch!(values, to_string(key))}
    end)
  end

  defp take(settings, fields), do: Map.new(fields, &{to_string(&1), json(Map.get(settings, &1))})

  # Values as they come back from the stored arguments (JSON).
  defp json(value), do: value |> Jason.encode!() |> Jason.decode!()
end
