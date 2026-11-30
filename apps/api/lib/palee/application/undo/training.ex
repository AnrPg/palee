defmodule Palee.Application.Undo.Training do
  @moduledoc """
  ADR-860: undo in training: coach notes written, edited and deleted. A
  deleted note comes back as a new note with the same text.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.CoachNotes
  alias Palee.Coaching

  @impl true
  def reversible_keys do
    %{
      "coach_note.create" => ~w(coach_note.delete coach_note.create),
      "coach_note.update" => ~w(coach_note.update),
      "coach_note.delete" => ~w(coach_note.create coach_note.delete)
    }
  end

  @impl true
  def run("coach_note.create", args, context) do
    subject =
      if args["subject_kind"] && args["subject_id"],
        do: %{kind: args["subject_kind"], id: args["subject_id"]}

    with {:ok, note} <-
           CoachNotes.create(context, args["client_id"], args["body"], subject, args["audience"]),
         do: {:ok, %{"id" => note.id}}
  end

  # The note must still read as the action left it.
  def run("coach_note.update", %{"id" => id, "body" => body, "expect" => expected}, context) do
    with :ok <- note_reads(context, id, expected),
         {:ok, _note} <- CoachNotes.update(context, id, body),
         do: {:ok, %{}}
  end

  def run("coach_note.delete", %{"id" => id, "body" => expected}, context) do
    with :ok <- note_reads(context, id, expected),
         :ok <- CoachNotes.delete(context, id),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  @doc "What a coach note's undo re-creates."
  def note_args(note) do
    %{
      "client_id" => note.client_user_id,
      "body" => note.body,
      "subject_kind" => Map.get(note, :subject_kind),
      "subject_id" => Map.get(note, :subject_id),
      "audience" => Map.get(note, :audience) || "private"
    }
  end

  defp note_reads(context, id, expected) when is_binary(id) do
    case Coaching.get_note(context, id) do
      %{body: ^expected} -> :ok
      _gone_or_changed -> {:error, :conflict}
    end
  end

  defp note_reads(_context, _id, _expected), do: {:error, :conflict}
end
