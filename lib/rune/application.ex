defmodule Rune.Application do
  @moduledoc """
  Rune OTP application.

  The runtime tree is intentionally light right now; the daemon, collectors, and
  fault-isolated background workers will plug into this supervisor next.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = []
    opts = [strategy: :one_for_one, name: Rune.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
