defmodule Palee.Infrastructure.Realtime.PhoenixRealtimePublisher do
  @behaviour Palee.Application.Ports.RealtimePublisher

  @impl true
  def broadcast(topic, event, payload) do
    Palee.AfterCommit.endpoint_broadcast(PaleeWeb.Endpoint, topic, event, payload)
  end
end
