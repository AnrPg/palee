defmodule Palee.Repo.Migrations.MessageAttachmentsLocationSearch do
  @moduledoc """
  ADR-1090: messages (person conversations and box threads) carry uploads
  and a location, and are searched anywhere inside a word.

  - `palee_search_fold(text)`: lower case without accents, final sigma as
    sigma, Cyrillic folded; the same table as
    `Palee.MessageAttachments.Domain.SearchText` (a test compares them).
  - On both message tables: `attachments` (jsonb snapshot),
    `attachments_status`, `attachments_text` (file and place names) and the
    generated `search_text` with a GIN trigram index.
  - A person message may have an empty body when it has attachments, and its
    author may update it (the snapshot refresh, a live location).
  - Uploads attached to messages are not dangling while their message exists.
  - A new upload purpose, `message_file` (safe documents up to 25 MB).
  """

  use Ecto.Migration

  @me "NULLIF(current_setting('app.user_id', true), '')::uuid"
  @from "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩΆΈΉΊΌΎΏΪΫάέήίόύώϊϋΐΰςÀÁÂÃÄÅÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÝÇÑàáâãäåèéêëìíîïòóôõöùúûüýÿçñАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯёЇІЄҐїієґ"
  @to "αβγδεζηθικλμνξοπρστυφχψωαεηιουωιυαεηιουωιυιυσaaaaaaeeeeiiiiooooouuuuycnaaaaaaeeeeiiiiooooouuuuyycnабвгдеежзийклмнопрстуфхцчшщъыьэюяеїієґїієґ"

  def up do
    execute("CREATE EXTENSION IF NOT EXISTS pg_trgm")

    execute("""
    CREATE OR REPLACE FUNCTION palee_search_fold(value text)
    RETURNS text
    LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
    AS $$ SELECT lower(translate(value, '#{@from}', '#{@to}')) $$
    """)

    for table <- ~w(person_messages messaging_messages)a do
      alter table(table) do
        add :attachments, :map, null: false, default: fragment("'[]'::jsonb")
        add :attachments_status, :string, null: false, default: "ready"
        add :attachments_text, :text, null: false, default: ""
      end

      execute("""
      ALTER TABLE #{table} ADD COLUMN search_text text
      GENERATED ALWAYS AS (palee_search_fold(body || ' ' || attachments_text)) STORED
      """)

      create constraint(table, :"#{table}_attachments_check",
               check:
                 "jsonb_typeof(attachments) = 'array' AND jsonb_array_length(attachments) <= 10 " <>
                   "AND attachments_status IN ('ready', 'processing', 'failed')"
             )

      execute("""
      CREATE INDEX #{table}_search_text_index ON #{table}
      USING gin (search_text gin_trgm_ops)
      """)
    end

    execute("ALTER TABLE person_messages DROP CONSTRAINT person_messages_body_check")

    create constraint(:person_messages, :person_messages_body_check,
             check:
               "char_length(body) <= 2000 AND " <>
                 "(char_length(body) >= 1 OR jsonb_array_length(attachments) > 0)"
           )

    create constraint(:messaging_messages, :messaging_messages_body_check,
             check:
               "char_length(body) <= 5000 AND " <>
                 "(char_length(body) >= 1 OR jsonb_array_length(attachments) > 0)"
           )

    # Only the author changes their own message, and only its attachments
    # (the application never updates anything else).
    execute("""
    CREATE POLICY person_messages_author_update_policy ON person_messages
    FOR UPDATE USING (author_id = #{@me}) WITH CHECK (author_id = #{@me})
    """)

    rewrite_attached(&Enum.uniq(&1 ++ ["person_message", "messaging_message"]))
    rewrite_purposes(&Enum.uniq(&1 ++ ["message_file"]))
    dangling_media(true)
  end

  def down do
    dangling_media(false)
    rewrite_purposes(&(&1 -- ["message_file"]))
    rewrite_attached(&(&1 -- ["person_message", "messaging_message"]))
    execute("DROP POLICY IF EXISTS person_messages_author_update_policy ON person_messages")

    drop constraint(:messaging_messages, :messaging_messages_body_check)
    execute("ALTER TABLE person_messages DROP CONSTRAINT person_messages_body_check")

    create constraint(:person_messages, :person_messages_body_check,
             check: "char_length(body) BETWEEN 1 AND 2000"
           )

    for table <- ~w(person_messages messaging_messages)a do
      execute("DROP INDEX IF EXISTS #{table}_search_text_index")
      drop constraint(table, :"#{table}_attachments_check")

      alter table(table) do
        remove :search_text
        remove :attachments_text
        remove :attachments_status
        remove :attachments
      end
    end

    execute("DROP FUNCTION IF EXISTS palee_search_fold(text)")
  end

  # The attached check is `(both null) OR (type IN (...) AND id not null)`.
  defp rewrite_attached(change) do
    flush()
    types = current_values("media_account_objects_attached_check") |> change.()

    execute(
      "ALTER TABLE media_account_objects DROP CONSTRAINT media_account_objects_attached_check"
    )

    execute("""
    ALTER TABLE media_account_objects ADD CONSTRAINT media_account_objects_attached_check CHECK (
      (attached_type IS NULL AND attached_id IS NULL) OR
      (attached_type IN (#{Enum.map_join(types, ", ", &"'#{&1}'")}) AND attached_id IS NOT NULL)
    )
    """)
  end

  defp rewrite_purposes(change) do
    flush()
    purposes = current_values("media_account_objects_purpose_check") |> change.()

    execute(
      "ALTER TABLE media_account_objects DROP CONSTRAINT media_account_objects_purpose_check"
    )

    execute(
      "ALTER TABLE media_account_objects ADD CONSTRAINT media_account_objects_purpose_check " <>
        "CHECK (purpose IN (#{Enum.map_join(purposes, ", ", &"'#{&1}'")}))"
    )
  end

  defp current_values(name) do
    %{rows: [[definition]]} =
      repo().query!(
        "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = $1",
        [name]
      )

    ~r/'([a-z0-9_]+)'/ |> Regex.scan(definition) |> Enum.map(&List.last/1)
  end

  # ADR-157's sweep restated with every consumer known now: posts, body
  # snapshots, meals and (ADR-1090) messages.
  defp dangling_media(with_messages?) do
    messages =
      if with_messages?,
        do: """
          WHEN 'person_message' THEN EXISTS (
            SELECT 1 FROM person_messages pm WHERE pm.id = m.attached_id)
          WHEN 'messaging_message' THEN EXISTS (
            SELECT 1 FROM messaging_messages mm WHERE mm.id = m.attached_id)
        """,
        else: ""

    execute("""
    CREATE OR REPLACE FUNCTION palee_dangling_post_media(cutoff timestamp, max_rows integer)
    RETURNS TABLE (user_id uuid, media_id uuid)
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      SELECT m.user_id, m.id
      FROM media_account_objects m
      WHERE m.attached_id IS NOT NULL AND m.attached_at < cutoff
        AND NOT CASE m.attached_type
          WHEN 'community_post' THEN EXISTS (
            SELECT 1 FROM community_posts p
            WHERE p.id = m.attached_id AND p.deleted_at IS NULL)
          WHEN 'profile_post' THEN EXISTS (
            SELECT 1 FROM community_profile_posts p
            WHERE p.id = m.attached_id AND p.deleted_at IS NULL)
          WHEN 'body_snapshot' THEN EXISTS (
            SELECT 1 FROM body_snapshots s WHERE s.id = m.attached_id)
          WHEN 'wellness_entry' THEN EXISTS (
            SELECT 1 FROM wellness_entries e
            WHERE e.id = m.attached_id AND e.deleted_at IS NULL)
          #{messages}
          ELSE true
        END
      ORDER BY m.attached_at
      LIMIT max_rows
    $$
    """)
  end
end
