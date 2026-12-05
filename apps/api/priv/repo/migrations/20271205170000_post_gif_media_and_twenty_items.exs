defmodule Palee.Repo.Migrations.PostGifMediaAndTwentyItems do
  @moduledoc """
  ADR-1070: animated GIFs in posts. A GIF is a person's own upload like a
  post photo or video (purpose `post_gif`), transcoded into a silent MP4.
  Posts keep their media as a JSON snapshot, so the mix of kinds needs no
  schema change; the cap on how many a post holds goes from 10 to 20.
  """

  use Ecto.Migration

  @table "media_account_objects"
  @constraint "media_account_objects_purpose_check"
  @purposes ~w(post_gif)
  @posts ~w(community_posts community_profile_posts)

  def up do
    rewrite_check(&Enum.uniq(&1 ++ @purposes))
    media_cap(20)
  end

  def down do
    for table <- @posts do
      execute("UPDATE #{table} SET media = media[1:10] WHERE cardinality(media) > 10")
    end

    media_cap(10)
    execute("DELETE FROM #{@table} WHERE purpose IN (#{in_list(@purposes)})")
    rewrite_check(&(&1 -- @purposes))
  end

  defp media_cap(max) do
    for table <- @posts do
      execute("ALTER TABLE #{table} DROP CONSTRAINT #{table}_media_check")

      execute(
        "ALTER TABLE #{table} ADD CONSTRAINT #{table}_media_check CHECK (cardinality(media) <= #{max})"
      )
    end
  end

  defp rewrite_check(change) do
    values = current_values() |> change.()
    execute("ALTER TABLE #{@table} DROP CONSTRAINT #{@constraint}")

    execute(
      "ALTER TABLE #{@table} ADD CONSTRAINT #{@constraint} CHECK (purpose IN (#{in_list(values)}))"
    )
  end

  defp current_values do
    flush()

    %{rows: [[definition]]} =
      repo().query!("SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = $1", [
        @constraint
      ])

    definition = definition |> String.split("::text[]") |> List.first()
    ~r/'([a-z0-9_]+)'/ |> Regex.scan(definition) |> Enum.map(&List.last/1)
  end

  defp in_list(values), do: Enum.map_join(values, ", ", &"'#{&1}'")
end
