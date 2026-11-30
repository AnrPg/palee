defmodule Palee.Repo.Migrations.ClassRestoredNotification do
  @moduledoc """
  ADR-860: a class cancel undone after the members heard of it tells them
  the class is on again and their place is back (`class_restored`).
  """

  use Ecto.Migration

  @notification_types ~w(class_restored)

  def up, do: rewrite_notification_types(&Enum.uniq(&1 ++ @notification_types))

  def down do
    execute("DELETE FROM notifications WHERE type IN (#{in_list(@notification_types)})")
    rewrite_notification_types(&(&1 -- @notification_types))
  end

  # The constraint is rebuilt by several milestones; read its current list
  # instead of restating it, so order never matters.
  defp rewrite_notification_types(change) do
    flush()

    %{rows: [[definition]]} =
      repo().query!("""
      SELECT pg_get_constraintdef(oid) FROM pg_constraint
      WHERE conname = 'notifications_type_check' AND conrelid = 'notifications'::regclass
      """)

    current = ~r/'([a-z0-9_]+)'/ |> Regex.scan(definition) |> Enum.map(&List.last/1)

    execute("ALTER TABLE notifications DROP CONSTRAINT notifications_type_check")

    execute(
      "ALTER TABLE notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (#{in_list(change.(current))}))"
    )
  end

  defp in_list(types), do: Enum.map_join(types, ", ", &"'#{&1}'")
end
