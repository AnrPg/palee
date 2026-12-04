defmodule Palee.Repo.Migrations.PasswordResetArchiveTakeover do
  @moduledoc """
  ADR-1030: password reset requests are archived, never deleted; any handler
  takes a request over at once; an unverified email still gets a link.

  - `password_reset_requests` keeps every request. A closed one (completed,
    rejected or dismissed) carries `closed_at`, `closed_outcome` and who
    closed it, so the vendor's log can still open it. Only one request per
    login is still open at a time (partial unique index).
  - `link_issue_count` and `previous_link_issued_by_user_id` tell a first
    link from a regenerated one (and whose link it replaced);
    `taken_over_from_user_id` / `taken_over_at` say who a take-over replaced.
  - `unverified_email` / `unverified_email_link_at`: the address a reset
    link was emailed to although the person never confirmed it.
  - `password_reset_request_hides` becomes `password_reset_request_archives`
    (a handler's own archive; reopening takes the row away).
  - `password_reset_log` gains `request_id` (each line opens its request)
    and the handler a take-over replaced; new events `taken_over`,
    `archived`, `reopened` and `link_emailed_unverified`.
  """
  use Ecto.Migration

  @old_events ~w(requested claimed released link_issued completed rejected dismissed
                 recovery_code_used link_emailed throttled)
  @new_events @old_events ++ ~w(taken_over archived reopened link_emailed_unverified)

  def up do
    alter table(:password_reset_requests) do
      add :closed_at, :utc_datetime_usec
      add :closed_outcome, :string
      add :closed_by_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :link_issue_count, :integer, null: false, default: 0

      add :previous_link_issued_by_user_id,
          references(:users, type: :binary_id, on_delete: :nilify_all)

      add :taken_over_from_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :taken_over_at, :utc_datetime_usec
      add :unverified_email, :string
      add :unverified_email_link_at, :utc_datetime_usec
    end

    execute("""
    UPDATE password_reset_requests SET link_issue_count = 1 WHERE link_issued_at IS NOT NULL
    """)

    create constraint(:password_reset_requests, :password_reset_requests_closed_outcome,
             check:
               "(closed_at IS NULL AND closed_outcome IS NULL) OR " <>
                 "(closed_at IS NOT NULL AND closed_outcome IN ('completed', 'rejected', 'dismissed'))"
           )

    drop unique_index(:password_reset_requests, [:login_id])

    create unique_index(:password_reset_requests, [:login_id],
             where: "closed_at IS NULL",
             name: :password_reset_requests_open_login_id_index
           )

    create index(:password_reset_requests, [:closed_at])

    rename table(:password_reset_request_hides), to: table(:password_reset_request_archives)
    rename table(:password_reset_request_archives), :inserted_at, to: :archived_at

    execute(
      "ALTER TABLE password_reset_request_archives RENAME CONSTRAINT " <>
        "password_reset_request_hides_pkey TO password_reset_request_archives_pkey"
    )

    alter table(:password_reset_log) do
      add :request_id,
          references(:password_reset_requests, type: :binary_id, on_delete: :nilify_all)

      add :previous_handler_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :previous_handler_handle, :string
    end

    create index(:password_reset_log, [:request_id, :inserted_at])

    # Lines written before this migration name the login only: the open
    # request of that login, if it is still there, is theirs.
    execute("""
    UPDATE password_reset_log l SET request_id = r.id
    FROM password_reset_requests r
    WHERE l.request_id IS NULL AND l.login_id = r.login_id
      AND l.inserted_at >= r.inserted_at - interval '5 seconds'
      AND l.event NOT IN ('link_emailed', 'throttled')
    """)

    replace_events(@new_events)
  end

  def down do
    execute("DELETE FROM password_reset_log WHERE event NOT IN (#{in_list(@old_events)})")
    replace_events(@old_events)

    drop index(:password_reset_log, [:request_id, :inserted_at])

    alter table(:password_reset_log) do
      remove :request_id
      remove :previous_handler_user_id
      remove :previous_handler_handle
    end

    execute(
      "ALTER TABLE password_reset_request_archives RENAME CONSTRAINT " <>
        "password_reset_request_archives_pkey TO password_reset_request_hides_pkey"
    )

    rename table(:password_reset_request_archives), :archived_at, to: :inserted_at
    rename table(:password_reset_request_archives), to: table(:password_reset_request_hides)

    execute("DELETE FROM password_reset_requests WHERE closed_at IS NOT NULL")

    drop index(:password_reset_requests, [:closed_at])

    drop index(:password_reset_requests, [:login_id],
           name: :password_reset_requests_open_login_id_index
         )

    create unique_index(:password_reset_requests, [:login_id])

    drop constraint(:password_reset_requests, :password_reset_requests_closed_outcome)

    alter table(:password_reset_requests) do
      remove :closed_at
      remove :closed_outcome
      remove :closed_by_user_id
      remove :link_issue_count
      remove :previous_link_issued_by_user_id
      remove :taken_over_from_user_id
      remove :taken_over_at
      remove :unverified_email
      remove :unverified_email_link_at
    end
  end

  defp replace_events(events) do
    drop constraint(:password_reset_log, :password_reset_log_event)

    create constraint(:password_reset_log, :password_reset_log_event,
             check: "event IN (#{in_list(events)})"
           )
  end

  defp in_list(values), do: Enum.map_join(values, ", ", &"'#{&1}'")
end
