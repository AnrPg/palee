defmodule Palee.Ranks.Ports.RankStore do
  @moduledoc """
  Persistence port of belts and levels (ADR-377). Every call runs in the
  box's tenant session (row security keeps each box to its own rows).
  """

  alias Palee.Ranks.{RankAward, RankLadder, RankSkillCheck}

  @type id :: Ecto.UUID.t()
  @type result(t) :: {:ok, t} | {:error, term()}

  @callback list_ladders() :: [RankLadder.t()]
  @callback get_ladder(id()) :: RankLadder.t() | nil
  @doc "Creates a ladder with its ranks (`ranks` as cast by `LadderPolicy`)."
  @callback insert_ladder(map(), [map()]) :: result(RankLadder.t())
  @doc "Changes a ladder and replaces its ranks: kept by id, new ones added, missing ones removed (`:rank_in_use` when awarded)."
  @callback update_ladder(RankLadder.t(), map(), [map()]) :: result(RankLadder.t())
  @callback archive_ladder(RankLadder.t(), DateTime.t()) :: result(RankLadder.t())
  @doc "ADR-860: brings an archived ladder of the box back."
  @callback restore_ladder(organization_id :: id(), id()) ::
              result(RankLadder.t()) | {:error, :not_found}
  @doc "ADR-860: whether anyone holds or held a rank of the ladder, or has a skill ticked on it."
  @callback ladder_in_use?(id()) :: boolean()

  @callback list_awards(user_id :: id()) :: [RankAward.t()]
  @callback get_award(id()) :: RankAward.t() | nil
  @callback insert_award(map()) :: result(RankAward.t())
  @callback revoke_award(RankAward.t(), map()) :: result(RankAward.t())

  @doc "The skills ticked for a person (ADR-400), on every ladder."
  @callback list_skill_checks(user_id :: id()) :: [RankSkillCheck.t()]
  @doc "The ticks of several people (a class, ADR-400 follow-up)."
  @callback list_skill_checks_for(user_ids :: [id()] | :all) :: [RankSkillCheck.t()]
  @doc "A person's ticks not yet told in a notification (ADR-400 follow-up)."
  @callback list_unnotified_checks(user_id :: id()) :: [RankSkillCheck.t()]
  @callback mark_checks_notified([id()], DateTime.t()) :: :ok
  @doc "The awards of several people (or everyone in the box), withdrawn ones included."
  @callback list_awards_for(user_ids :: [id()] | :all) :: [RankAward.t()]
  @doc "Ticks a skill (person, rank, skill id); ticking it again updates the date, coach and note."
  @callback put_skill_check(map()) :: result(RankSkillCheck.t())
  @doc "Unticks a skill; `:ok` also when it was not ticked."
  @callback delete_skill_check(user_id :: id(), rank_id :: id(), skill_id :: id()) :: :ok
end
