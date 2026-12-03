defmodule Palee.Journal.Ports.NudgeScheduler do
  @moduledoc "ADR-1000: schedules a person's Journal push of a day and the welcome after a first post."

  @callback schedule_push(Ecto.UUID.t(), Date.t(), String.t(), DateTime.t()) ::
              :ok | {:error, term()}
  @callback schedule_first_post_welcome(Ecto.UUID.t(), Ecto.UUID.t(), Ecto.UUID.t() | nil) :: :ok
end
