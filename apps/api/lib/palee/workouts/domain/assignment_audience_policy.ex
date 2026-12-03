defmodule Palee.Workouts.Domain.AssignmentAudiencePolicy do
  @moduledoc """
  ADR-125: who a workout assignment may target, and what a class variant is.

  Pure rules over already-resolved facts (tenant membership roles, the optional
  source slot). Assignee roles always come from the membership in the acting
  organization, never from the global account role (F-29).

  - Athletes and members are valid assignees; staff and non-members are not.
  - A class variant (an assignment with a source slot) targets exactly one
    member — it is that member's version of a class they booked.
  - Members receive personal programming only through an explicit package
    grant; athletes keep the rollout-governed ADR-040 behaviour.
  """

  @assignee_roles [:athlete, :member]
  @member_modes %{
    "class_workout" => :class_workout,
    "class_variant" => :class_variant,
    "personal" => :personal
  }

  @type classified :: %{
          required(:athletes) => [String.t()],
          required(:members) => [String.t()],
          optional(:dual) => [String.t()]
        }

  @doc """
  Splits assignee ids into athletes and members using `roles_by_user`
  (user id => the person's tenant roles: a list, one role, or nil). Any id
  that holds neither client role rejects the whole selection.

  ADR-997: a person holds several roles («Από κοντά και online» is both), and
  one role that allows the assignment is enough. A personal WOD goes to such a
  person as an athlete (online programming), with `dual` listing them so the
  caller can fall back to the member's day-WOD rules; a class variant
  (`source_slot_id`) is a member's, so they count as a member there.
  """
  @spec classify(
          [String.t()],
          %{optional(String.t()) => [atom()] | atom() | nil},
          String.t() | nil
        ) ::
          {:ok, classified()} | {:error, :invalid_athletes}
  def classify(assignee_ids, roles_by_user, source_slot_id \\ nil) when is_list(assignee_ids) do
    ids = Enum.uniq(assignee_ids)
    roles = Map.new(ids, &{&1, roles_by_user |> Map.get(&1) |> List.wrap()})
    has? = fn id, role -> role in Map.fetch!(roles, id) end

    if Enum.all?(ids, fn id -> Enum.any?(@assignee_roles, &has?.(id, &1)) end) do
      {athletes, members} =
        if is_binary(source_slot_id),
          do: ids |> Enum.split_with(&(not has?.(&1, :member))),
          else: ids |> Enum.split_with(&has?.(&1, :athlete))

      {:ok,
       %{
         athletes: athletes,
         members: members,
         dual: Enum.filter(ids, &(has?.(&1, :athlete) and has?.(&1, :member)))
       }}
    else
      {:error, :invalid_athletes}
    end
  end

  @doc "A class variant must target exactly one member and nobody else."
  @spec validate_class_variant(String.t() | nil, classified()) ::
          :ok | {:error, :class_variant_requires_single_member}
  def validate_class_variant(nil, _classified), do: :ok
  def validate_class_variant(_slot_id, %{athletes: [], members: [_member]}), do: :ok

  def validate_class_variant(_slot_id, _classified),
    do: {:error, :class_variant_requires_single_member}

  @doc "Members need an explicit `personal_programming` package grant."
  @spec requires_explicit_entitlement?(atom()) :: boolean()
  def requires_explicit_entitlement?(:member), do: true
  def requires_explicit_entitlement?(_role), do: false

  @doc "Whose tenant role allows starting an assignment addressed to them."
  @spec may_execute_assignment?([atom()] | atom() | nil) :: boolean()
  def may_execute_assignment?(roles),
    do: roles |> List.wrap() |> Enum.any?(&(&1 in @assignee_roles))

  @doc "The derived assignment kind exposed to clients."
  @spec kind(String.t() | nil) :: String.t()
  def kind(nil), do: "personal"
  def kind(_source_slot_id), do: "class_variant"

  @doc "Whether an assignee link is live (neither rejected nor archived)."
  @spec live_status?(atom() | String.t() | nil) :: boolean()
  def live_status?(status), do: status in [nil, :accepted, "accepted"]

  @doc """
  Parses the member programming mode of the admin profile flow. A missing mode
  is a class variant (ADR-785 ζ): changing a class for everyone is only ever
  done when asked for by name (`class_workout`).
  """
  @spec member_programming_mode(String.t() | nil) ::
          {:ok, :class_workout | :class_variant | :personal}
          | {:error, :invalid_programming_mode}
  def member_programming_mode(nil), do: {:ok, :class_variant}

  def member_programming_mode(mode) when is_binary(mode) do
    case Map.fetch(@member_modes, mode) do
      {:ok, parsed} -> {:ok, parsed}
      :error -> {:error, :invalid_programming_mode}
    end
  end

  def member_programming_mode(_mode), do: {:error, :invalid_programming_mode}
end
