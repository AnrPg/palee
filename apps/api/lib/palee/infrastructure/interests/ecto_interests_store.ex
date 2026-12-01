defmodule Palee.Infrastructure.Interests.EctoInterestsStore do
  @moduledoc "Ecto adapter of a person's interests (ADR-183, ADR-950)."

  @behaviour Palee.Interests.Ports.InterestsStore

  import Ecto.Query

  alias Palee.Interests.{AccountInterestOther, AccountInterests}
  alias Palee.Repo

  @impl true
  def get(%{user_id: user_id}) do
    row = Repo.get(AccountInterests, user_id)
    others = others(user_id)

    if is_nil(row) and others == [], do: nil, else: present(row, others)
  end

  @impl true
  def put(%{user_id: user_id}, %{disciplines: disciplines, levels: levels, others: others}, now) do
    row = %{
      user_id: user_id,
      disciplines: disciplines,
      levels: levels,
      inserted_at: now,
      updated_at: now
    }

    {1, [saved]} =
      Repo.insert_all(AccountInterests, [row],
        on_conflict: {:replace, [:disciplines, :levels, :updated_at]},
        conflict_target: :user_id,
        returning: true
      )

    Repo.delete_all(from(o in AccountInterestOther, where: o.user_id == ^user_id))

    rows =
      others
      |> Enum.with_index()
      |> Enum.map(fn {other, position} ->
        %{
          user_id: user_id,
          position: position,
          name: other.name,
          folded: other.folded,
          group: other.group,
          level: other.level,
          inserted_at: now,
          updated_at: now
        }
      end)

    if rows != [], do: Repo.insert_all(AccountInterestOther, rows)

    {:ok, present(saved, others(user_id))}
  end

  @impl true
  def adopt_others(folded, target) do
    %{rows: [[moved]]} =
      Repo.query!("SELECT palee_interest_others_adopt($1, $2)", [folded, target])

    moved
  end

  @impl true
  def popular(limit) do
    %{rows: rows} = Repo.query!("SELECT key FROM palee_popular_disciplines($1)", [limit])
    Enum.map(rows, fn [key] -> key end)
  end

  defp others(user_id) do
    AccountInterestOther
    |> where([o], o.user_id == ^user_id)
    |> order_by([o], asc: o.position)
    |> Repo.all()
  end

  defp present(row, others) do
    %{
      disciplines: (row && row.disciplines) || [],
      levels: (row && row.levels) || %{},
      others:
        Enum.map(others, fn other ->
          %{name: other.name, folded: other.folded, group: other.group, level: other.level}
        end)
    }
  end
end
