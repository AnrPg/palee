defmodule Palee.Interests.Ports.InterestsStore do
  @moduledoc """
  A person's own interests (ADR-183, ADR-950); `get/1` and `put/3` are the
  context user's own. The two platform calls never name a person.
  """

  @type other :: %{
          name: String.t(),
          folded: String.t(),
          group: String.t() | nil,
          level: String.t() | nil
        }
  @type interests :: %{
          disciplines: [String.t()],
          levels: %{String.t() => String.t()},
          others: [other()]
        }

  @callback get(context :: map()) :: interests() | nil
  @callback put(context :: map(), interests(), DateTime.t()) ::
              {:ok, interests()} | {:error, term()}

  @doc "Every person's «Άλλο» named `folded` becomes `target`; how many moved."
  @callback adopt_others(folded :: String.t(), target :: String.t()) :: non_neg_integer()

  @doc "Discipline keys, most done and offered first."
  @callback popular(limit :: pos_integer()) :: [String.t()]
end
