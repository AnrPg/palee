defmodule Palee.Application.CreateFinancePackage do
  alias Palee.Application.Fiscal.SoldItemTax
  alias Palee.Application.PackageBranches
  alias Palee.Application.Payments.OnlineSales
  alias Palee.{ActivityLog, Finance}

  def call(params), do: Finance.create_package(params)

  @doc """
  ADR-186 §8: a branch manager's package is valid at their branches only.
  ADR-271: a paid package created while online payments work starts sold
  online, unless the request says otherwise (the owner's choice).
  """
  def call(context, params, now \\ DateTime.utc_now()) do
    with :ok <- SoldItemTax.check(context, params),
         {:ok, params} <- PackageBranches.for_create(context, params),
         {:ok, package} <-
           Finance.create_package(context, OnlineSales.owner_choice(params, now)) do
      package =
        if package[:sold_online_chosen_at],
          do: package,
          else: OnlineSales.default_on_create(context, package)

      note_copy(context, params, package)
      {:ok, OnlineSales.with_visibility(context, package)}
    end
  end

  # ADR-920: a copy is recorded as «Αντέγραψε πακέτο», naming both.
  defp note_copy(context, params, package) do
    case params["copy_of"] || params[:copy_of] do
      id when is_binary(id) and id != "" ->
        source = Finance.get_package(context, id)
        source_name = (source && source[:name]) || ""

        ActivityLog.note(%{
          action: "package.duplicate",
          subject: %{"package_id" => package[:id], "copy_of" => id},
          subject_label: "#{source_name} → #{package[:name]}",
          details: %{
            changes: [%{field: "package", before: source_name, after: package[:name]}]
          }
        })

      _none ->
        :ok
    end
  end
end
