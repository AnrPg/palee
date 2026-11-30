defmodule Palee.Application.Undo.Settings do
  @moduledoc """
  ADR-860: undo in the box's settings, website and integrations. Each part
  keeps its own module; this one lists their keys and hands an operation to
  the part that owns it.

    * `Settings.Box`: the settings screen, time zone, AI, first-run checklist;
    * `Settings.Website`: the website's settings, draft and primary domain;
    * `Settings.PublicProfile`: the public profile's draft, publish, hide;
    * `Settings.Integrations`: webhooks, SMS/Viber, message wording, automations.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Undo.Area
  alias Palee.Application.Undo.Settings.{Box, Integrations, PublicProfile, Website}

  @parts [Box, Website, PublicProfile, Integrations]

  @impl true
  def reversible_keys,
    do: Enum.reduce(@parts, %{}, &Map.merge(&2, &1.reversible_keys()))

  @impl true
  def run(name, args, context) do
    case Enum.find(@parts, &(name in Area.operations(&1))) do
      nil -> {:error, :invalid_undo_arguments}
      part -> part.run(name, args, context)
    end
  end
end
