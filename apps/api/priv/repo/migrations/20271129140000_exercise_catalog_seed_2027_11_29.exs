defmodule Palee.Repo.Migrations.ExerciseCatalogSeed20271129 do
  @moduledoc """
  The built-in exercise catalog moves from the 2027-11-22 seed to the
  2027-11-29 seed: «Shoulder Dislocate» is renamed «Shoulder Pass-through»
  (the word "dislocate" confused people; it is the band or dowel shoulder
  mobility drill), keeps «Shoulder Dislocate(s)» as resolve aliases and gains
  «PVC Pass-through» and «Band Pass-through» (resolve) plus «Dislocates» and
  «Περάσματα ώμων» (search); serratus anterior becomes a secondary target.

  The exercise id (`shoulder-dislocate`) stays: WOD exercise links, match
  memories, PR records, typed-name rows and the injury and focus rules all
  point at the id, so nothing that refers to the exercise changes. Text people
  wrote («10 shoulder dislocates») is theirs and is not rewritten; it still
  resolves through the alias.

  Written as a seed-to-seed diff, so the next catalog edit can reuse it:

  - label: changed only when the row still carries the old seed's label and
    the new name is free (no other exercise label or resolve alias holds it);
  - aliases: the new seed's aliases of each kind are upserted with their seed
    position (a resolve alias another exercise already holds is skipped), the
    old seed's aliases the new seed dropped are removed, and an alias equal
    to the new label is removed (a label is never stored twice);
  - targets: replaced when they are still exactly the old seed's, otherwise
    (edited in the vendor console) only folded in upwards (a missing muscle
    added, a weaker role promoted, nothing removed), as in ADR-731.

  The statement triggers bump `reference_catalog_state.revision`, so every pod
  reloads its catalog copy within one poll; the search index is re-pushed by
  `Palee.Catalog.Cache` when it loads the new revision.
  """

  use Ecto.Migration

  @from "priv/repo/reference/exercise_catalog_seed_2027_11_22.json"
  @to "priv/repo/reference/exercise_catalog_seed_2027_11_29.json"
  @rank %{"primary" => 3, "secondary" => 2, "stabilizer" => 1}

  def up, do: apply_diff(read(@from), read(@to), :merge_up)

  def down, do: apply_diff(read(@to), read(@from), :keep)

  defp apply_diff(from, to, on_edited_targets) do
    kinds = Map.new(to["muscles"], &{&1["id"], &1["kind"]})
    parents = Map.new(to["muscles"], &{&1["id"], &1["parent_id"]})
    previous = Map.new(from["exercises"], &{&1["id"], &1})

    Enum.each(to["exercises"], fn exercise ->
      id = exercise["id"]
      old = previous[id]

      if old != nil and old != exercise and builtin?(id) do
        put_label(id, old["label"], exercise["label"])
        put_aliases(id, old, exercise)
        put_targets(id, old["muscles"], exercise["muscles"], on_edited_targets, kinds, parents)
      end
    end)
  end

  defp read(path), do: Application.app_dir(:palee, path) |> File.read!() |> Jason.decode!()

  defp builtin?(id) do
    %{rows: rows} = sql("SELECT 1 FROM exercises WHERE id = $1 AND origin = 'builtin'", [id])
    rows != []
  end

  # -- Label --------------------------------------------------------------------

  defp put_label(_id, label, label), do: :ok

  defp put_label(id, old_label, new_label) do
    key = normalize(new_label)

    sql(
      """
      UPDATE exercises SET label = $3, normalized = $4, updated_at = now()
      WHERE id = $1 AND normalized = $2
        AND NOT EXISTS (SELECT 1 FROM exercises o WHERE o.normalized = $4 AND o.id <> $1)
        AND NOT EXISTS (
          SELECT 1 FROM exercise_aliases a
          WHERE a.kind = 'resolve' AND a.normalized = $4 AND a.exercise_id <> $1
        )
      """,
      [id, normalize(old_label), new_label, key]
    )
  end

  # -- Aliases ------------------------------------------------------------------

  defp put_aliases(id, old, new) do
    %{rows: [[label_key]]} = sql("SELECT normalized FROM exercises WHERE id = $1", [id])

    sql("DELETE FROM exercise_aliases WHERE exercise_id = $1 AND normalized = $2", [id, label_key])

    for kind <- ["resolve", "search"] do
      field = if kind == "resolve", do: "aliases", else: "search_aliases"
      wanted = alias_keys(new[field], label_key)
      dropped = Map.keys(alias_keys(old[field], nil)) -- Map.keys(wanted)

      if dropped != [] do
        sql(
          "DELETE FROM exercise_aliases WHERE exercise_id = $1 AND kind = $2 AND normalized = ANY($3)",
          [id, kind, dropped]
        )
      end

      for {key, {name, position}} <- wanted, kind == "search" or resolve_free?(id, key) do
        sql(
          """
          INSERT INTO exercise_aliases (id, exercise_id, alias, normalized, kind, position, inserted_at)
          VALUES ($1, $2, $3, $4, $5, $6, now())
          ON CONFLICT (exercise_id, kind, normalized)
            DO UPDATE SET alias = EXCLUDED.alias, position = EXCLUDED.position
          """,
          [Ecto.UUID.bingenerate(), id, name, key, kind, position]
        )
      end
    end
  end

  # `%{normalized => {alias, position}}`, without the label's own key, first spelling wins.
  defp alias_keys(names, label_key) do
    names
    |> Enum.map(&{normalize(&1), &1})
    |> Enum.reject(fn {key, _name} -> key == label_key end)
    |> Enum.uniq_by(fn {key, _name} -> key end)
    |> Enum.with_index()
    |> Map.new(fn {{key, name}, position} -> {key, {name, position}} end)
  end

  defp resolve_free?(id, key) do
    %{rows: rows} =
      sql(
        """
        SELECT 1 FROM exercises WHERE normalized = $2 AND id <> $1
        UNION ALL
        SELECT 1 FROM exercise_aliases WHERE kind = 'resolve' AND normalized = $2 AND exercise_id <> $1
        """,
        [id, key]
      )

    rows == []
  end

  # -- Targets ------------------------------------------------------------------

  defp put_targets(_id, muscles, muscles, _mode, _kinds, _parents), do: :ok

  defp put_targets(id, old_muscles, new_muscles, mode, kinds, parents) do
    current = current_targets(id)

    cond do
      target_set(current) == target_set(old_muscles) ->
        sql("DELETE FROM exercise_muscle_targets WHERE exercise_id = $1", [id])
        Enum.each(new_muscles, &insert_target(id, &1, kinds))

      mode == :merge_up ->
        merge_up(id, current, new_muscles, kinds, parents)

      true ->
        :ok
    end
  end

  defp current_targets(id) do
    %{rows: rows} =
      sql("SELECT muscle_id, role FROM exercise_muscle_targets WHERE exercise_id = $1", [id])

    Enum.map(rows, fn [muscle, role] -> %{"id" => muscle, "role" => role} end)
  end

  defp target_set(muscles), do: MapSet.new(muscles, &{&1["id"], &1["role"]})

  # Only upwards: add what is missing, promote a weaker role, remove nothing.
  # A head is not added when its group already holds an equal or stronger role.
  defp merge_up(id, current, wanted, kinds, parents) do
    held = Map.new(current, &{&1["id"], &1["role"]})

    Enum.reduce(wanted, held, fn %{"id" => muscle, "role" => role} = target, held ->
      group = if kinds[muscle] == "head", do: parents[muscle], else: muscle

      cond do
        group != muscle and Map.has_key?(held, group) and @rank[held[group]] >= @rank[role] ->
          held

        not Map.has_key?(held, muscle) ->
          insert_target(id, target, kinds)
          Map.put(held, muscle, role)

        @rank[role] > @rank[held[muscle]] ->
          sql(
            "UPDATE exercise_muscle_targets SET role = $3 WHERE exercise_id = $1 AND muscle_id = $2",
            [id, muscle, role]
          )

          Map.put(held, muscle, role)

        true ->
          held
      end
    end)
  end

  defp insert_target(id, %{"id" => muscle, "role" => role}, kinds) do
    sql(
      """
      INSERT INTO exercise_muscle_targets (exercise_id, muscle_id, muscle_kind, role)
      VALUES ($1, $2, $3, $4)
      """,
      [id, muscle, Map.fetch!(kinds, muscle), role]
    )
  end

  # Same key as `Palee.Catalog.Domain.Reference.normalize_name/1`.
  defp normalize(name) do
    name
    |> String.normalize(:nfc)
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s_-]+/u, " ")
  end

  defp sql(query, params), do: repo().query!(query, params)
end
