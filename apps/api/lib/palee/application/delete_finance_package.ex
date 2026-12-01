defmodule Palee.Application.DeleteFinancePackage do
  @moduledoc """
  ADR-920: deleting a subscription package for good.

  A package that someone holds or ever held, that was requested at the
  desk, or that a company contract or season sells, keeps its history and
  cannot be deleted: staff see who and how much, and may retire it instead
  (moving those who hold it now, when there are any). Everything else is
  deleted with its settings, and other packages stop naming it.
  """

  alias Palee.Application.PackageBranches
  alias Palee.{ActivityLog, Finance, Identity}

  # The holders named on the screen; the rest are counted.
  @named 8

  @doc "What keeps the package from being deleted, with the holders' names."
  def usage(context, package_id) do
    with :ok <- PackageBranches.authorize_change(context, package_id, %{}),
         {:ok, usage} <- Finance.package_usage(context, package_id) do
      {:ok, present(usage)}
    end
  end

  @doc """
  Deletes the package, or answers `{:error, {:package_in_use, usage}}`
  (usage as `usage/2` presents it). Recorded as «Διέγραψε πακέτο».
  """
  def call(context, package_id) do
    with :ok <- PackageBranches.authorize_change(context, package_id, %{}),
         {:ok, package} <- deleted(context, package_id) do
      ActivityLog.note(%{
        subject: %{"package_id" => package.id},
        subject_label: package.name,
        details: %{"name" => package.name, "code" => package.code}
      })

      {:ok, package}
    end
  end

  defp deleted(context, package_id) do
    case Finance.delete_package(context, package_id) do
      {:error, {:package_in_use, usage}} -> {:error, {:package_in_use, present(usage)}}
      other -> other
    end
  end

  defp present(usage) do
    people =
      usage.current_user_ids
      |> Enum.take(@named)
      |> Identity.list_by_ids()
      |> Enum.map(&%{id: &1.id, nickname: &1.nickname, avatar_url: Map.get(&1, :avatar_url)})
      |> Enum.sort_by(&String.downcase(&1.nickname || ""))

    usage
    |> Map.delete(:current_user_ids)
    |> Map.put(:current_people, people)
  end
end
