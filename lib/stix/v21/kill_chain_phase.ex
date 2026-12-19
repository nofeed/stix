defmodule Stix.V21.KillChainPhase do
  @moduledoc """
  A phase of a kill chain (section 2.11).

      iex> phase = Stix.V21.KillChainPhase.new!(kill_chain_name: "foo", phase_name: "pre-attack")
      iex> phase.phase_name
      "pre-attack"
  """

  use Stix.V21.Schema, required: [kill_chain_name: :string, phase_name: :string]
end
