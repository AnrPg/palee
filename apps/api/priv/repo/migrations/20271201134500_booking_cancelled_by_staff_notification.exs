defmodule Palee.Repo.Migrations.BookingCancelledByStaffNotification do
  @moduledoc """
  ADR-904 (ANR, 2026-12-01): staff cancel a member's seat from the class
  page. The member's notice is the notification type
  `booking_cancelled_by_staff`.
  """

  use Ecto.Migration

  @types ~w(booking_cancelled_by_staff)

  def up, do: rewrite_notification_types(&Enum.uniq(&1 ++ @types))

  def down do
    execute(
      "DELETE FROM notifications WHERE type IN (#{Enum.map_join(@types, ", ", &"'#{&1}'")})"
    )

    rewrite_notification_types(&(&1 -- @types))
  end

  defp rewrite_notification_types(change) do
    flush()

    %{rows: [[definition]]} =
      repo().query!("""
      SELECT pg_get_constraintdef(oid) FROM pg_constraint
      WHERE conname = 'notifications_type_check' AND conrelid = 'notifications'::regclass
      """)

    current = Regex.scan(~r/'([a-z0-9_]+)'/, definition) |> Enum.map(&List.last/1)

    execute("ALTER TABLE notifications DROP CONSTRAINT notifications_type_check")

    execute(
      "ALTER TABLE notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (#{Enum.map_join(change.(current), ", ", &"'#{&1}'")}))"
    )
  end
end
