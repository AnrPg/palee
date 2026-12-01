defmodule Palee.Repo.Migrations.BookingsUsecTimestamps do
  @moduledoc """
  Requests for a seat are answered in the order they were made (ADR-226
  follow-up: switching a class to automatic confirmation approves the waiting
  requests while seats last). `bookings.inserted_at` kept only whole seconds,
  so two requests made in the same second had no order between them.

  Raising a `timestamp` column's precision is binary coercible in Postgres:
  no table rewrite and no index rebuild, only a short lock.
  """

  use Ecto.Migration

  def up do
    alter table(:bookings) do
      modify :inserted_at, :naive_datetime_usec, from: :naive_datetime
      modify :updated_at, :naive_datetime_usec, from: :naive_datetime
    end
  end

  def down do
    alter table(:bookings) do
      modify :inserted_at, :naive_datetime, from: :naive_datetime_usec
      modify :updated_at, :naive_datetime, from: :naive_datetime_usec
    end
  end
end
