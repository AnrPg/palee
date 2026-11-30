defmodule Palee.Application.BoxScreens.BoxScreenAdmin do
  @moduledoc """
  Staff › Box screens (ADR-253), from the phone or the console:

    * list, create (with a pairing code), rename or move to a branch, remove
      (the TV is disconnected at once);
    * a new pairing code (moves the screen to another device);
    * the override: pin what a screen shows (`wod`, `timer`, `leaderboard`,
      `bookings` or one `class`, optionally until a time) and
      «Επιστροφή στο αυτόματο». Who changed it last is kept; the paired TV
      hears it at once.

  Branch-scoped staff (ADR-186) see and manage only their branches' screens;
  a whole-box screen needs staff of every branch.
  """

  alias Palee.{BoxScreens, Facility, Organizations, Scheduling, Spaces}
  alias Palee.Scheduling.Domain.ClassWorkouts
  alias Palee.Application.BoxScreens.{BoxScreenSignals, BoxScreenToday, ScreenPresenter}
  alias Palee.Application.Undo.Values

  @screen_fields [:name, :location_id, :space_id, :concurrent_mode]
  @override_fields [
    :override_view,
    :override_slot_id,
    :override_until,
    :override_workout_id,
    :override_split_slot_id
  ]

  def list(context) do
    now = BoxScreens.now()
    scope = Organizations.location_scope(context)

    screens =
      context
      |> BoxScreens.list()
      |> Enum.filter(&BoxScreens.in_scope?(scope, &1.location_id))

    names = ScreenPresenter.names(Enum.map(screens, & &1.focus_changed_by_id))

    %{
      screens: Enum.map(screens, &ScreenPresenter.view(&1, names, now)),
      max_screens: BoxScreens.max_screens(),
      override_views: BoxScreens.override_views()
    }
  end

  @doc "`{:ok, %{screen, pairing_code: %{code, expires_at}}}`."
  def create(context, params) do
    now = BoxScreens.now()
    location_id = blank(param(params, :location_id))

    with :ok <- branch(context, location_id),
         {:ok, screen, code} <-
           BoxScreens.create(
             context,
             %{name: param(params, :name), location_id: location_id},
             context.user_id,
             now
           ) do
      # ADR-860: a new screen can be taken back; not made again, since its
      # pairing code is shown once.
      Palee.Undo.offer(%{
        undo:
          {"box_screen.remove",
           %{"id" => screen.id, "expect" => Values.pick(screen, @screen_fields)}},
        label: screen.name
      })

      {:ok, %{screen: ScreenPresenter.view(screen, %{}, now), pairing_code: code}}
    end
  end

  def update(context, id, params) do
    now = BoxScreens.now()

    with {:ok, current} <- fetch(context, id),
         {:ok, changes} <- changes(context, params),
         {:ok, changes} <- room_and_mode(context, current, changes, params),
         {:ok, screen} <- BoxScreens.update(context, id, changes) do
      BoxScreenSignals.hint(context.organization_id, "screen")

      Values.offer_edit(
        "box_screen.update",
        %{"id" => screen.id},
        current,
        screen,
        @screen_fields,
        screen.name
      )

      {:ok, %{screen: ScreenPresenter.view(screen, now)}}
    end
  end

  @doc "What a screen's undo writes back and checks: its name, branch, room and mode."
  def screen_fields, do: @screen_fields

  @doc "A screen's pin as its undo keeps it, or nil when it follows the day."
  def override_of(%{override_view: nil}), do: nil
  def override_of(screen), do: Values.pick(screen, @override_fields)

  # ADR-860: the pin the screen had before (or none) comes back.
  defp offer_override(before, screen) do
    was = override_of(before)
    now = override_of(screen)
    args = %{"id" => screen.id}

    Palee.Undo.offer(%{
      undo: {"box_screen.override", Map.merge(args, %{"override" => was, "expect" => now})},
      redo: {"box_screen.override", Map.merge(args, %{"override" => now, "expect" => was})},
      label: screen.name
    })
  end

  def delete(context, id) do
    with {:ok, screen} <- fetch(context, id),
         :ok <- not_found(BoxScreens.delete(context, screen.id)) do
      BoxScreenSignals.disconnect(screen.id)
      :ok
    end
  end

  @doc "`{:ok, %{screen, pairing_code}}`: a new code, replacing any pending one."
  def pairing_code(context, id) do
    now = BoxScreens.now()

    with {:ok, _screen} <- fetch(context, id),
         {:ok, screen, code} <- BoxScreens.new_pairing_code(context, id, now) do
      {:ok, %{screen: ScreenPresenter.view(screen, now), pairing_code: code}}
    end
  end

  @doc "Pins what the screen shows: `view`, optional `slot_id` (today's class) and `until`."
  def put_override(context, id, params) do
    now = BoxScreens.now()

    with {:ok, before} <- fetch(context, id),
         slot_ids = BoxScreenToday.slot_ids(context, before, now),
         {:ok, screen} <-
           BoxScreens.set_override(
             context,
             id,
             %{
               view: param(params, :view),
               slot_id: param(params, :slot_id),
               until: param(params, :until),
               workout_id:
                 class_workout(context, param(params, :slot_id), param(params, :workout_id)),
               split_slot_id: param(params, :split_slot_id)
             },
             slot_ids,
             context.user_id,
             now
           ) do
      ScreenPresenter.announce(context, screen, now)
      offer_override(before, screen)
      {:ok, %{screen: ScreenPresenter.view(screen, now)}}
    end
  end

  @doc "«Επιστροφή στο αυτόματο»."
  def delete_override(context, id) do
    now = BoxScreens.now()

    with {:ok, before} <- fetch(context, id),
         {:ok, screen} <- BoxScreens.clear_override(context, id, context.user_id, now) do
      ScreenPresenter.announce(context, screen, now)
      offer_override(before, screen)
      {:ok, %{screen: ScreenPresenter.view(screen, now)}}
    end
  end

  defp fetch(context, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %{} = screen <- BoxScreens.get(context, id),
         true <- BoxScreens.in_scope?(Organizations.location_scope(context), screen.location_id) do
      {:ok, screen}
    else
      _missing -> {:error, :box_screen_not_found}
    end
  end

  defp changes(context, params) do
    changes =
      for key <- [:name, :location_id], has_param?(params, key), into: %{} do
        {key, param(params, key)}
      end

    case Map.fetch(changes, :location_id) do
      {:ok, location_id} ->
        location_id = blank(location_id)
        with :ok <- branch(context, location_id), do: {:ok, %{changes | location_id: location_id}}

      :error ->
        {:ok, changes}
    end
  end

  # The screen's branch: one of the box's active branches the staff member
  # works at, or the whole box (staff of every branch only).
  defp branch(context, location_id) do
    scope = Organizations.location_scope(context)

    cond do
      not BoxScreens.in_scope?(scope, location_id) ->
        {:error, :invalid_screen_branch}

      is_nil(location_id) ->
        :ok

      match?({:ok, _id}, Ecto.UUID.cast(location_id)) and
          match?(%{archived_at: nil}, Facility.get_location(context, location_id)) ->
        :ok

      true ->
        {:error, :invalid_screen_branch}
    end
  end

  # ADR-746: the room the screen follows (one of its branch's, or none) and
  # how classes that run together show.
  defp room_and_mode(context, current, changes, params) do
    location_id = Map.get(changes, :location_id, current.location_id)

    with {:ok, changes} <- room(context, changes, params, location_id, current) do
      if has_param?(params, :concurrent_mode) do
        with {:ok, mode} <- BoxScreens.concurrent_mode(param(params, :concurrent_mode)),
             do: {:ok, Map.put(changes, :concurrent_mode, mode)}
      else
        {:ok, changes}
      end
    end
  end

  defp room(context, changes, params, location_id, current) do
    space_id =
      if has_param?(params, :space_id),
        do: blank(param(params, :space_id)),
        else: current.space_id

    cond do
      is_nil(space_id) ->
        {:ok, Map.put(changes, :space_id, nil)}

      room_of?(context, space_id, location_id) ->
        {:ok, Map.put(changes, :space_id, space_id)}

      # A branch change drops a room of the old branch.
      not has_param?(params, :space_id) ->
        {:ok, Map.put(changes, :space_id, nil)}

      true ->
        {:error, :invalid_screen_space}
    end
  end

  defp room_of?(context, space_id, location_id) do
    with {:ok, id} <- Ecto.UUID.cast(space_id),
         %{archived_at: nil, location_id: space_location} <- Spaces.get_space(context, id) do
      is_nil(location_id) or space_location in [nil, location_id]
    else
      _missing -> false
    end
  end

  # A pin's WOD must be one of the class's WODs; anything else follows «Τώρα».
  defp class_workout(_context, _slot_id, nil), do: nil
  defp class_workout(_context, _slot_id, ""), do: nil

  defp class_workout(context, slot_id, workout_id) do
    with {:ok, slot_id} <- Ecto.UUID.cast(slot_id || ""),
         %{} = slot <- Scheduling.get_slot(context, slot_id),
         true <- ClassWorkouts.member?(slot, workout_id) do
      workout_id
    else
      _other -> nil
    end
  end

  defp not_found({:error, :not_found}), do: {:error, :box_screen_not_found}
  defp not_found(other), do: other

  defp blank(""), do: nil
  defp blank(value), do: value

  defp has_param?(params, key),
    do: Map.has_key?(params, key) or Map.has_key?(params, Atom.to_string(key))

  defp param(params, key), do: Map.get(params, key, Map.get(params, Atom.to_string(key)))
end
