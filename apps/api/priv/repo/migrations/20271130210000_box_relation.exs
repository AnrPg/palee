defmodule Palee.Repo.Migrations.BoxRelation do
  @moduledoc """
  ADR-871: the relation with a box (Μέλος box, Online αθλητής, or both).

    * `memberships.relation_basis` – the subscriptions active on the finance
      profile at the last refresh (sorted ids, `""` for none). When the set
      changes the client roles follow the packages. Existing profiles are
      baselined here, so nothing changes on deploy; `NULL` (a new profile)
      means "never worked out", and its first packages set the relation.
    * `box_relation_requests` – a person asking their box for another
      relation. `requested` until staff answer; an accepted request is
      `applied` at once or `scheduled` until `starts_on`. One open
      (`requested` or `scheduled`) per person and box. The box sees and
      handles its requests; the person reads their own, at any box.
    * Notification types `box_relation_changed`, `box_relation_requested`,
      `box_relation_request_declined`. The constraint is rewritten from what
      the database holds, so types other migrations add are kept.
  """

  use Ecto.Migration

  @types ~w(box_relation_changed box_relation_requested box_relation_request_declined)

  def up do
    alter table(:memberships) do
      add :relation_basis, :text
    end

    execute("""
    UPDATE memberships AS m
    SET relation_basis = COALESCE((
      SELECT string_agg(s.id::text, ',' ORDER BY s.id::text)
      FROM membership_package_subscriptions AS s
      WHERE (s.membership_id = m.id OR s.id IN (
              SELECT b.membership_package_subscription_id
              FROM finance_subscription_beneficiaries AS b
              WHERE b.membership_id = m.id AND b.removed_at IS NULL))
        AND s.status = 'active'
        AND (s.starts_on IS NULL OR s.starts_on <= CURRENT_DATE)
        AND (s.ends_on IS NULL OR s.ends_on >= CURRENT_DATE)
    ), '')
    """)

    create table(:box_relation_requests, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :from_relation, :string
      add :to_relation, :string, null: false
      add :starts_on, :date
      add :status, :string, null: false, default: "requested"
      add :decided_at, :utc_datetime_usec
      add :decided_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :applied_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:box_relation_requests, :box_relation_requests_status_check,
             check: "status IN ('requested', 'scheduled', 'applied', 'declined', 'cancelled')"
           )

    create constraint(:box_relation_requests, :box_relation_requests_relation_check,
             check:
               "to_relation IN ('member', 'athlete', 'both') AND (from_relation IS NULL OR from_relation IN ('member', 'athlete', 'both'))"
           )

    create constraint(:box_relation_requests, :box_relation_requests_decided_check,
             check: "(status = 'requested') = (decided_at IS NULL)"
           )

    create constraint(:box_relation_requests, :box_relation_requests_applied_check,
             check: "(status = 'applied') = (applied_at IS NOT NULL)"
           )

    create unique_index(:box_relation_requests, [:organization_id, :user_id],
             name: :box_relation_requests_one_open_index,
             where: "status IN ('requested', 'scheduled')"
           )

    create index(:box_relation_requests, [:organization_id, :status, :inserted_at])
    create index(:box_relation_requests, [:status, :starts_on], where: "status = 'scheduled'")
    create index(:box_relation_requests, [:user_id, :inserted_at])

    execute("""
    CREATE TRIGGER box_relation_requests_apply_tenant_context
    BEFORE INSERT OR UPDATE ON box_relation_requests
    FOR EACH ROW EXECUTE FUNCTION palee_apply_tenant_context()
    """)

    org = "organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid"
    me = "user_id = NULLIF(current_setting('app.user_id', true), '')::uuid"

    execute("""
    CREATE POLICY box_relation_requests_tenant_policy ON box_relation_requests
    FOR ALL USING (#{org}) WITH CHECK (#{org})
    """)

    execute("""
    CREATE POLICY box_relation_requests_owner_read_policy ON box_relation_requests
    FOR SELECT USING (#{me})
    """)

    execute("ALTER TABLE box_relation_requests ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE box_relation_requests FORCE ROW LEVEL SECURITY")

    rewrite_notification_types(&Enum.uniq(&1 ++ @types))
  end

  def down do
    execute(
      "DELETE FROM notifications WHERE type IN ('box_relation_changed', 'box_relation_requested', 'box_relation_request_declined')"
    )

    rewrite_notification_types(&(&1 -- @types))
    drop table(:box_relation_requests)

    alter table(:memberships) do
      remove :relation_basis
    end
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
