defmodule Palee.Application.UpdateClassType do
  alias Palee.Application.CreateClassType
  alias Palee.Scheduling

  def call(context, id, params) do
    before = Scheduling.get_class_type(context, id)

    with {:ok, type} <- Scheduling.update_class_type(context, id, attrs(params)) do
      # ADR-860: the values before can come back.
      Palee.Application.Undo.Scheduling.ClassTypes.offer_update(before, type)
      {:ok, type}
    end
  end

  def call(id, params), do: Scheduling.update_class_type(id, attrs(params))

  defp attrs(params) do
    CreateClassType.put_phase_b(
      %{
        name: params[:name] || params["name"],
        sort_order: params[:sort_order] || params["sort_order"] || 0
      },
      params
    )
  end
end
