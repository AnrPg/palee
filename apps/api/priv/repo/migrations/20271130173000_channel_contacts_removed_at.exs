defmodule Palee.Repo.Migrations.ChannelContactsRemovedAt do
  @moduledoc """
  ADR-860: a contact taken off its person (the undo of a contact staff
  added, once messages went to it) keeps its row, so the message history
  and its costs stay; `removed_at` hides it from the person and from
  sending. Saving the person's number again brings the same row back.
  """

  use Ecto.Migration

  def change do
    alter table(:channel_contacts) do
      add :removed_at, :utc_datetime_usec
    end
  end
end
