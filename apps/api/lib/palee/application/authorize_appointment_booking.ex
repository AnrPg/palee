defmodule Palee.Application.AuthorizeAppointmentBooking do
  @moduledoc """
  ADR-980: who may book appointments (PT sessions, assessments) at a box.

  The rule is the client's relation with the box (`BoxRelation`, ADR-871):
  an «Online αθλητής» only trains remotely on a personal programme, so they
  are offered no slots and every booking for them is refused, also one staff
  make on their behalf. The web hides the screen with the same rule.
  """

  alias Palee.Organizations
  alias Palee.Organizations.Domain.BoxRelation

  @doc "Whether the person may book appointments at the context's box."
  def allowed?(%{organization_id: organization_id}, user_id) do
    organization_id
    |> Organizations.member_roles(user_id)
    |> BoxRelation.may_book_appointments?()
  end

  @doc "`:ok`, or the error an online athlete gets."
  def check(context, user_id) do
    if allowed?(context, user_id),
      do: :ok,
      else: {:error, :online_athlete_books_no_appointments}
  end
end
