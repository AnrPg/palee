defmodule Palee.Application.Undo.Scheduling.Appointments do
  @moduledoc """
  ADR-860: undo of a PT or assessment slot published: the slots go again
  (cancelled) while nobody booked them; redo publishes them again (new ids).
  Bookings, attendance and cancels of booked sessions move package sessions
  and tell the client, so they stay out.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{CancelAppointmentSlot, CreateAppointmentSlot}
  alias Palee.{Appointments, Undo}

  def reversible_keys,
    do: %{"appointment.slot_create" => ~w(appointment.slot_remove appointment.slot_create)}

  def offer_create([first | _] = slots, params) do
    Undo.offer(%{
      undo: {"appointment.slot_remove", %{ids: Enum.map(slots, & &1.id)}},
      redo: {"appointment.slot_create", %{params: params}},
      label: Palee.Application.UndoOperations.person_label(first.coach_id)
    })
  end

  def offer_create(_slots, _params), do: :ok

  def run("appointment.slot_remove", %{"ids" => ids}, context) when is_list(ids) do
    slots = Enum.map(ids, &Appointments.get_slot(context, &1))

    with :ok <-
           expect(
             Enum.all?(
               slots,
               &((&1 && is_nil(&1.cancelled_at)) and Map.get(&1, :bookings, []) == [])
             )
           ),
         :ok <-
           Enum.reduce_while(ids, :ok, fn id, :ok ->
             case CancelAppointmentSlot.call(context, %{id: context.user_id}, id) do
               {:ok, _slot} -> {:cont, :ok}
               error -> {:halt, error}
             end
           end),
         do: {:ok, %{}}
  end

  def run("appointment.slot_create", %{"params" => params}, context) do
    with {:ok, slots} <-
           CreateAppointmentSlot.call_at_branches(context, %{id: context.user_id}, params),
         do: {:ok, %{"ids" => Enum.map(slots, & &1.id)}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
