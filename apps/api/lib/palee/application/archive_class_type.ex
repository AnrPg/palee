defmodule Palee.Application.ArchiveClassType do
  alias Palee.Scheduling

  def call(context, id, replacement_id) do
    with {:ok, type} <- Scheduling.archive_class_type(context, id, blank_to_nil(replacement_id)) do
      # ADR-860: archived, so it can come back (unless its classes moved).
      Palee.Application.Undo.Scheduling.ClassTypes.offer_delete(type)
      {:ok, type}
    end
  end

  def call(id, replacement_id),
    do: Scheduling.archive_class_type(id, blank_to_nil(replacement_id))

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
