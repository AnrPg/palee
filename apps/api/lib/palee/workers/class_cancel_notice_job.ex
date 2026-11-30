defmodule Palee.Workers.ClassCancelNoticeJob do
  @moduledoc """
  ADR-860: announces a class cancel once the undo hold has passed
  (`Palee.Application.ClassCancelNotices`). A class brought back in the
  meantime is announced to nobody. A retry is safe: each member's notice is
  keyed by the class and the cancel's moment (one per member), and the
  booking emails keep their own sent keys.
  """

  use Oban.Worker, queue: :notifications, max_attempts: 5

  require Logger

  alias Palee.Application.{ClassCancelNotices, OwnershipKeys}

  @doc "Schedules the announcements after the hold; false without a job runner."
  def schedule(organization_id, classes) do
    if Oban.whereis(Oban) do
      %{organization_id: organization_id, classes: classes}
      |> new(schedule_in: Palee.Undo.hold_seconds())
      |> Oban.insert()
      |> case do
        {:ok, _job} ->
          true

        {:error, reason} ->
          Logger.warning("class_cancel_notice_schedule_failed #{inspect(reason)}")
          false
      end
    else
      false
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    with {:ok, %{"organization_id" => organization_id, "classes" => classes}} <-
           OwnershipKeys.require_tenant_args(args) do
      ClassCancelNotices.deliver(%{organization_id: organization_id}, classes)
    end
  end
end
