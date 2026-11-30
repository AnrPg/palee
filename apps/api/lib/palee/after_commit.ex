defmodule Palee.AfterCommit do
  @moduledoc """
  ADR-860: effects that leave the database (realtime hints, in-process domain
  events) wait for the database work around them to be kept.

  Inside `collect/1` (the undo engine runs every undo and redo inside one
  database transaction this way) an effect handed to `defer/1` is queued;
  the caller runs the queue with `flush/1` once the transaction committed,
  or drops it when it rolled back, so nobody hears of a change that never
  happened. Outside `collect/1` an effect runs at once, as before.

  Work kept in the database (notifications, Oban jobs, push jobs) needs no
  deferring: it is part of the transaction and goes with it.
  """

  require Logger

  @key {__MODULE__, :queue}

  @doc "Runs `fun` now, or after the commit when inside `collect/1`."
  @spec defer((-> any())) :: :ok
  def defer(fun) when is_function(fun, 0) do
    case Process.get(@key) do
      queue when is_list(queue) ->
        Process.put(@key, [fun | queue])
        :ok

      _none ->
        _result = fun.()
        :ok
    end
  end

  @doc "`Phoenix.PubSub.broadcast/3`, after the commit when inside `collect/1`."
  def broadcast(pubsub, topic, message) do
    defer(fn -> Phoenix.PubSub.broadcast(pubsub, topic, message) end)
  end

  @doc "`Endpoint.broadcast/3`, after the commit when inside `collect/1`."
  def endpoint_broadcast(endpoint, topic, event, payload) do
    defer(fn -> endpoint.broadcast(topic, event, payload) end)
  end

  @doc "True while effects are being collected."
  def collecting?, do: is_list(Process.get(@key))

  @doc """
  Runs `fun` while collecting effects: `{result, effects}`, the effects in
  the order they were deferred. A nested collect hands its effects to the
  outer one.
  """
  @spec collect((-> result)) :: {result, [(-> any())]} when result: var
  def collect(fun) when is_function(fun, 0) do
    if collecting?() do
      {fun.(), []}
    else
      Process.put(@key, [])

      try do
        result = fun.()
        {result, Enum.reverse(Process.get(@key) || [])}
      after
        Process.delete(@key)
      end
    end
  end

  @doc "Runs the effects of a kept transaction; one failing never stops the others."
  @spec flush([(-> any())]) :: :ok
  def flush(effects) when is_list(effects) do
    Enum.each(effects, fn effect ->
      try do
        effect.()
      rescue
        error ->
          Logger.error("after_commit_failed " <> Exception.format(:error, error, __STACKTRACE__))
      catch
        kind, reason -> Logger.error("after_commit_failed #{inspect({kind, reason})}")
      end
    end)
  end
end
