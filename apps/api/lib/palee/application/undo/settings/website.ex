defmodule Palee.Application.Undo.Settings.Website do
  @moduledoc """
  ADR-860: undo of the box's website (ADR-352, ADR-530): an edit of its
  settings (the look and section switches as they wait in the draft, the
  rest as they are live), a thrown-away draft, and the primary domain.

  An edit that sets the Conversions API token offers nothing (the token is
  a secret). Adding or removing a domain reaches DNS and certificates
  outside Palee and is never undone (`PaleeWeb.RouteUndo`).
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.BoxSite.SiteAdmin
  alias Palee.Application.Undo.Settings.Fields
  alias Palee.BoxSite
  alias Palee.BoxSite.Domain.SiteSettingsPolicy
  alias Palee.Undo

  @fields ~w(section_order hidden_sections public_schedule public_wod faq translation_locales
             visible_locales forms_enabled meta_pixel_id ga4_measurement_id gtm_container_id
             conversions_api_enabled template palette appearance calm_motion)
  @pairs [~w(section_order hidden_sections), ~w(translation_locales visible_locales)]

  def reversible_keys do
    %{
      "website.update" => ~w(website.restore),
      "website.draft_discard" => ~w(website.draft_restore website.draft_discard),
      "website.domain_primary" => ~w(website.domain_primary)
    }
  end

  # ── Offers ──────────────────────────────────────────────────────────────

  @doc "Offers the undo of a settings edit, from the settings before and after it."
  def offer_update(params, before, now) do
    if Map.has_key?(params, "conversions_api_token"),
      do: :ok,
      else:
        Fields.offer(
          "website.restore",
          %{},
          Fields.changed(view(before), view(now), @fields, @pairs),
          nil
        )
  end

  @doc "A thrown-away draft comes back as it was."
  def offer_draft_discard(before) do
    case draft(before) do
      draft when draft == %{} ->
        :ok

      draft ->
        Undo.offer(%{
          undo: {"website.draft_restore", %{"draft" => draft}},
          redo: {"website.draft_discard", %{"draft" => draft}}
        })
    end
  end

  @doc "The host that was primary before becomes primary again."
  def offer_primary(%{id: previous}, %{id: id, host: host}) when previous != id do
    Undo.offer(%{
      undo: {"website.domain_primary", %{"id" => previous, "expect" => id}},
      redo: {"website.domain_primary", %{"id" => id, "expect" => previous}},
      label: host
    })
  end

  def offer_primary(_previous, _domain), do: :ok

  @doc "The primary host now, or nil."
  def primary(context), do: context |> BoxSite.list_domains() |> Enum.find(& &1.primary)

  # ── Operations ──────────────────────────────────────────────────────────

  def run("website.restore", %{"set" => set, "expect" => expected}, context) do
    with :ok <- expect(Fields.reads?(view(BoxSite.settings(context)), expected)),
         {:ok, _settings} <- SiteAdmin.update(context, set),
         do: {:ok, %{}}
  end

  def run("website.draft_restore", %{"draft" => _draft} = args, context) do
    with :ok <- expect(draft(BoxSite.settings(context)) == %{}),
         {:ok, _settings} <- SiteAdmin.update(context, args["draft"]),
         do: {:ok, %{}}
  end

  def run("website.draft_discard", %{"draft" => expected}, context) do
    with :ok <- expect(draft(BoxSite.settings(context)) == expected),
         {:ok, _settings} <- SiteAdmin.discard_draft(context),
         do: {:ok, %{}}
  end

  def run("website.domain_primary", %{"id" => id, "expect" => expected}, context) do
    with :ok <- expect(match?(%{id: ^expected}, primary(context))),
         {:ok, _domain} <- SiteAdmin.make_primary(context, id),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # What the owner sees in the editor: live values with the draft applied.
  defp view(settings) do
    settings
    |> SiteSettingsPolicy.drafted()
    |> Fields.view(Enum.map(@fields, &String.to_existing_atom/1))
  end

  defp draft(settings), do: settings |> SiteSettingsPolicy.draft_values() |> Fields.plain()
end
