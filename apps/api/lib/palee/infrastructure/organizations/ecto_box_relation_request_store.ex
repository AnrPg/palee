defmodule Palee.Infrastructure.Organizations.EctoBoxRelationRequestStore do
  @moduledoc "ADR-871: relation requests in Postgres (RLS by box; the person reads their own)."

  @behaviour Palee.Organizations.Ports.BoxRelationRequestStore

  import Ecto.Query

  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Organizations.BoxRelationRequest
  alias Palee.Repo

  @open ~w(requested scheduled)

  @impl true
  def create(params) do
    params
    |> BoxRelationRequest.create_changeset()
    |> Repo.insert()
    |> case do
      {:ok, request} ->
        {:ok, normalize(request)}

      {:error, %Ecto.Changeset{errors: errors} = changeset} ->
        if Keyword.has_key?(errors, :organization_id),
          do: {:error, :box_relation_request_open},
          else: {:error, changeset}
    end
  end

  @impl true
  def get(id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        BoxRelationRequest |> box_scope() |> where([r], r.id == ^id) |> Repo.one() |> normalize()

      :error ->
        nil
    end
  end

  @impl true
  def open_for(user_id) do
    BoxRelationRequest
    |> box_scope()
    |> where([r], r.user_id == ^user_id and r.status in @open)
    |> Repo.one()
    |> normalize()
  end

  @impl true
  def list_requested do
    BoxRelationRequest
    |> box_scope()
    |> where([r], r.status == "requested")
    |> order_by([r], asc: r.inserted_at, asc: r.id)
    |> Repo.all()
    |> Enum.map(&normalize/1)
  end

  @impl true
  def list_due(%Date{} = today) do
    BoxRelationRequest
    |> box_scope()
    |> where([r], r.status == "scheduled" and r.starts_on <= ^today)
    |> order_by([r], asc: r.starts_on, asc: r.inserted_at)
    |> Repo.all()
    |> Enum.map(&normalize/1)
  end

  # The person's own requests across boxes: the owner-read policy lets them
  # see their rows whatever box they are at, so there is no box scope here.
  @impl true
  def open_by_organization(_user_id, []), do: %{}

  def open_by_organization(user_id, organization_ids) do
    BoxRelationRequest
    |> where(
      [r],
      r.user_id == ^user_id and r.status in @open and r.organization_id in ^organization_ids
    )
    |> Repo.all()
    |> Map.new(&{&1.organization_id, normalize(&1)})
  end

  @impl true
  def transition(id, from, params) do
    Repo.transaction(fn ->
      with {:ok, id} <- Ecto.UUID.cast(id),
           %BoxRelationRequest{} = request <- locked(id) do
        if request.status in from do
          request
          |> BoxRelationRequest.update_changeset(params)
          |> Repo.update()
          |> case do
            {:ok, updated} -> normalize(updated)
            {:error, changeset} -> Repo.rollback(changeset)
          end
        else
          Repo.rollback(:box_relation_request_closed)
        end
      else
        _ -> Repo.rollback(:not_found)
      end
    end)
  end

  defp locked(id) do
    BoxRelationRequest
    |> box_scope()
    |> where([r], r.id == ^id)
    |> lock("FOR UPDATE")
    |> Repo.one()
  end

  defp box_scope(queryable) do
    case RepoContext.current_setting("app.organization_id") do
      organization_id when is_binary(organization_id) and organization_id != "" ->
        from(row in queryable, where: field(row, :organization_id) == ^organization_id)

      _ ->
        from(row in queryable, where: false)
    end
  end

  defp normalize(nil), do: nil

  defp normalize(%BoxRelationRequest{} = request),
    do: request |> Map.from_struct() |> Map.drop([:__meta__])
end
