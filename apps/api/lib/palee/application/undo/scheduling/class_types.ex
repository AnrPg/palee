defmodule Palee.Application.Undo.Scheduling.ClassTypes do
  @moduledoc """
  ADR-860: undo of a class type created, edited or deleted. A deleted type
  is archived, so it comes back as it was; a delete that moved its upcoming
  classes to another type is not offered (the classes would stay moved).
  A created type goes again only while no upcoming class uses it.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{ArchiveClassType, UpdateClassType}
  alias Palee.{Scheduling, Undo}

  @fields ~w(name sort_order credit_cost kind levels audiences)a

  def reversible_keys do
    %{
      "class_type.create" => ~w(class_type.archive class_type.restore),
      "class_type.update" => ~w(class_type.fields),
      "class_type.delete" => ~w(class_type.restore class_type.archive)
    }
  end

  def offer_create(type), do: offer(type, "class_type.archive", "class_type.restore")

  def offer_delete(%{future_classes_reassigned: moved} = type) when moved in [0, nil],
    do: offer(type, "class_type.restore", "class_type.archive")

  def offer_delete(_type), do: :ok

  def offer_update(%{} = before, %{} = updated) do
    if snapshot(before) != snapshot(updated) do
      Undo.offer(%{
        undo:
          {"class_type.fields",
           %{id: before.id, set: snapshot(before), expect: snapshot(updated)}},
        redo:
          {"class_type.fields",
           %{id: before.id, set: snapshot(updated), expect: snapshot(before)}},
        label: updated.name
      })
    end

    :ok
  end

  def offer_update(_before, _updated), do: :ok

  defp offer(type, undo_op, redo_op) do
    Undo.offer(%{
      undo: {undo_op, %{id: type.id}},
      redo: {redo_op, %{id: type.id}},
      label: type.name
    })
  end

  def run("class_type.archive", %{"id" => id}, context) do
    with %{} = type <- Scheduling.get_class_type(context, id) || {:error, :conflict},
         :ok <- expect(is_nil(Map.get(type, :archived_at))) do
      case ArchiveClassType.call(context, id, nil) do
        {:ok, _type} -> {:ok, %{}}
        # Upcoming classes use it now.
        {:error, {:class_type_replacement_required, _count}} -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run("class_type.restore", %{"id" => id}, context) do
    case Scheduling.restore_class_type(context, id) do
      {:ok, _type} -> {:ok, %{}}
      {:error, :class_type_not_archived} -> {:error, :conflict}
      error -> error
    end
  end

  def run("class_type.fields", %{"id" => id, "set" => set, "expect" => expected}, context) do
    with %{} = type <- Scheduling.get_class_type(context, id) || {:error, :conflict},
         :ok <- expect(snapshot(type) == expected),
         {:ok, _type} <- UpdateClassType.call(context, id, set),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  @doc "A class type's editable values as the undo stores them."
  def snapshot(type),
    do: type |> Map.take(@fields) |> Map.new(fn {key, value} -> {Atom.to_string(key), value} end)
end
