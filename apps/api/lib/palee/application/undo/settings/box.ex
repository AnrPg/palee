defmodule Palee.Application.Undo.Settings.Box do
  @moduledoc """
  ADR-860: undo of the box's settings: the settings screen, the confirmed
  time zone, the AI switches and model (never the key: it is a secret) and
  the steps of the first-run checklist. Each undo writes the previous
  values back through the same service, if the fields still read as the
  action left them.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{AdminOnboarding, GetAdminSettings, GymAiSettings, UpdateAdminSettings}
  alias Palee.Application.Undo.Settings.Fields
  alias Palee.{Organizations, Undo}

  @sections ~w(gamification finance scheduling workouts public_page)
  @row_fields ~w(id inserted_at updated_at organization_id)
  @ai_fields ~w(scaling_enabled voice_enabled model)

  def reversible_keys do
    %{
      "settings.update" => ~w(settings.restore),
      "settings.time_zone" => ~w(settings.time_zone),
      "settings.ai" => ~w(settings.ai),
      "settings.onboarding" => ~w(settings.onboarding)
    }
  end

  # ── Offers ──────────────────────────────────────────────────────────────

  @doc "The settings screen as plain maps per section (and the provider kind)."
  def snapshot(payload) do
    plain =
      Fields.plain(
        Map.take(payload, [:gamification, :finance, :scheduling, :workouts, :public_page])
      )

    @sections
    |> Map.new(&{&1, Map.drop(Map.get(plain, &1) || %{}, @row_fields)})
    |> Map.put("provider", %{"kind" => get_in(payload, [:provider, :kind])})
  end

  @doc "Offers the undo of a settings save, from the screen before and after it."
  def offer_update(before, now) do
    {old, new} =
      Enum.reduce(["provider" | @sections], {%{}, %{}}, fn section, {old, new} ->
        a = Map.get(before, section, %{})
        b = Map.get(now, section, %{})
        keys = (Map.keys(a) ++ Map.keys(b)) |> Enum.uniq()

        case Fields.changed(a, b, keys) do
          {changed, _} when changed == %{} -> {old, new}
          {a, b} -> {Map.put(old, section, a), Map.put(new, section, b)}
        end
      end)

    Fields.offer("settings.restore", %{}, {old, new}, nil)
  end

  @doc "ADR-176: a confirmed zone that replaced another confirmed one can be put back."
  def offer_time_zone(%{confirmed: true, timezone: previous}, zone, "confirmed")
      when is_binary(previous) and previous != zone do
    Undo.offer(%{
      undo: {"settings.time_zone", %{"zone" => previous, "expect" => zone}},
      redo: {"settings.time_zone", %{"zone" => zone, "expect" => previous}},
      label: zone
    })
  end

  def offer_time_zone(_before, _zone, _source), do: :ok

  @doc "The AI switches and model; a save that sets or removes the key offers nothing."
  def offer_ai(params, before, now) do
    if key_change?(params) do
      :ok
    else
      changed = Fields.changed(ai_view(before), ai_view(now), @ai_fields)
      Fields.offer("settings.ai", %{}, changed, nil)
    end
  end

  defp key_change?(params),
    do:
      Enum.any?(
        ~w(api_key remove_key)a,
        &(Map.has_key?(params, &1) or Map.has_key?(params, Atom.to_string(&1)))
      )

  defp ai_view(settings), do: Fields.view(settings, ai_fields())

  @doc """
  A step completed, skipped or reopened, or the checklist hidden or shown.
  The time-zone step (it also confirms the zone) and the finished tour
  have no way back.
  """
  def offer_onboarding(before, params) do
    action = value(params, :action)
    step = value(params, :step)

    case {action, step} do
      {action, step} when action in ~w(complete skip reopen) and step != "timezone" ->
        offer_step(before, action, step)

      {action, _step} when action in ~w(dismiss restore) ->
        offer_popup(before, action)

      _other ->
        :ok
    end
  end

  defp offer_step(before, action, step) do
    old = step_status(before, step)
    new = status_after(action)

    if old != new do
      Undo.offer(%{
        undo:
          {"settings.onboarding", %{"action" => action_to(old), "step" => step, "expect" => new}},
        redo: {"settings.onboarding", %{"action" => action, "step" => step, "expect" => old}},
        label: step
      })
    end

    :ok
  end

  defp offer_popup(before, action) do
    old = popup(before)
    new = if action == "dismiss", do: "dismissed", else: "shown"

    if old != new do
      back = if action == "dismiss", do: "restore", else: "dismiss"

      Undo.offer(%{
        undo: {"settings.onboarding", %{"action" => back, "expect" => new}},
        redo: {"settings.onboarding", %{"action" => action, "expect" => old}}
      })
    end

    :ok
  end

  # ── Operations ──────────────────────────────────────────────────────────

  def run("settings.restore", %{"set" => set, "expect" => expected}, context) do
    with {:ok, payload} <- GetAdminSettings.call(context),
         current = snapshot(payload),
         :ok <- expect(Enum.all?(expected, &section_reads?(current, &1))),
         {:ok, _payload} <- UpdateAdminSettings.call(context, atomize_sections(set)),
         do: {:ok, %{}}
  end

  def run("settings.time_zone", %{"zone" => zone, "expect" => expected}, context) do
    status = Organizations.timezone_status(context.organization_id)

    with :ok <- expect(status.confirmed and status.timezone == expected),
         {:ok, _settings} <- Organizations.set_timezone(context, zone, "confirmed"),
         do: {:ok, %{}}
  end

  def run("settings.ai", %{"set" => set, "expect" => expected}, context) do
    current = context |> GymAiSettings.get() |> ai_view()

    with :ok <- expect(Fields.reads?(current, expected)),
         {:ok, _settings} <- GymAiSettings.update(context, set),
         do: {:ok, %{}}
  end

  def run("settings.onboarding", %{"action" => action, "expect" => expected} = args, context) do
    step = args["step"]

    with {:ok, state} <- Organizations.get_onboarding_state(context),
         :ok <- expect(if(step, do: step_status(state, step), else: popup(state)) == expected),
         {:ok, _checklist} <-
           AdminOnboarding.update(
             context,
             Map.reject(%{"action" => action, "step" => step}, &is_nil(elem(&1, 1)))
           ),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ─────────────────────────────────────────────────────────────

  defp section_reads?(current, {section, fields}),
    do: Fields.reads?(Map.get(current, section, %{}), fields)

  # The settings services read the sections' atom keys (as the API casts them).
  defp atomize_sections(set),
    do:
      Map.new(set, fn {section, fields} ->
        {String.to_existing_atom(section), Fields.atomize(fields)}
      end)

  defp ai_fields, do: Enum.map(@ai_fields, &String.to_existing_atom/1)

  defp step_status(state, step) do
    cond do
      step in (state["completed"] || []) -> "completed"
      step in (state["skipped"] || []) -> "skipped"
      true -> "open"
    end
  end

  defp status_after("complete"), do: "completed"
  defp status_after("skip"), do: "skipped"
  defp status_after("reopen"), do: "open"

  defp action_to("completed"), do: "complete"
  defp action_to("skipped"), do: "skip"
  defp action_to("open"), do: "reopen"

  defp popup(state), do: if(is_nil(state["dismissed_at"]), do: "shown", else: "dismissed")

  defp value(params, key), do: Map.get(params, key) || Map.get(params, Atom.to_string(key))
end
