defmodule Palee.Application.Undo.FinanceSettings do
  @moduledoc """
  ADR-860: undo of the finance-area settings that move no money: «Ποιος
  βλέπει τα πακέτα» (ADR-553) and the featured package (ADR-596). They only
  decide who sees which package on the public page, the website and the
  member's renewal; no charge, payment, receipt, holding or balance changes,
  and nobody is told.

  Every operation first needs `:manage_packages` now (the right the screens
  need), so a right taken away also takes away undoing what it allowed.

  Every operation sets one value back (`value`) while it still reads as the
  action left it (`expect`), so the same operation undoes and redoes.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Payments.PackageAudience
  alias Palee.{Finance, Organizations}

  @impl true
  def reversible_keys do
    %{
      "package_audience.update" => ~w(package_audience.set_box),
      "package_audience.featured_update" => ~w(package_audience.set_featured),
      "package_audience.package_update" => ~w(package_audience.set_package),
      "package_audience.exception_add" => ~w(package_audience.set_exception),
      "package_audience.exception_remove" => ~w(package_audience.set_exception)
    }
  end

  @impl true
  def run(name, args, context) do
    with :ok <- Organizations.authorize_capability(context, :manage_packages),
         do: apply_op(name, args, context)
  end

  defp apply_op("package_audience.set_box", %{"value" => value, "expect" => expected}, context) do
    with :ok <- expect(Finance.package_audience(context).policy.box == expected),
         {:ok, _settings} <- PackageAudience.set_box(context, value),
         do: {:ok, %{}}
  end

  defp apply_op(
         "package_audience.set_featured",
         %{"value" => value, "expect" => expected},
         context
       ) do
    with :ok <- expect(Finance.package_audience(context).featured == expected),
         {:ok, _settings} <- PackageAudience.set_featured(context, value),
         do: {:ok, %{}}
  end

  defp apply_op(
         "package_audience.set_package",
         %{"id" => id, "value" => value, "expect" => expected},
         context
       ) do
    with :ok <-
           expect(Map.get(Finance.package_audience(context).policy.packages, id) == expected),
         {:ok, _package} <- PackageAudience.set_package(context, id, value),
         do: {:ok, %{}}
  end

  defp apply_op(
         "package_audience.set_exception",
         %{"user_id" => user_id, "value" => value, "expect" => expected} = args,
         context
       ) do
    package_id = args["package_id"]

    with :ok <-
           expect(PackageAudience.exception_effect(context, user_id, package_id) == expected),
         {:ok, _settings} <- set_exception(context, user_id, package_id, value),
         do: {:ok, %{}}
  end

  defp apply_op(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp set_exception(context, user_id, package_id, nil) do
    context
    |> Finance.package_audience()
    |> Map.fetch!(:exceptions)
    |> Enum.find(&(&1.user_id == user_id and &1.package_id == package_id))
    |> case do
      nil -> {:error, :conflict}
      exception -> PackageAudience.delete_exception(context, exception.id)
    end
  end

  defp set_exception(context, user_id, package_id, effect) do
    PackageAudience.put_exception(context, %{
      "user_id" => user_id,
      "package_id" => package_id,
      "effect" => effect
    })
  end
end
