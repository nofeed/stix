defmodule Stix.V21.Tool do
  @moduledoc """
  Legitimate software that threat actors can use in attacks (section 4.18).

      iex> Stix.V21.Tool.new!(name: "VNC", tool_types: ["remote-access"]).name
      "VNC"
  """

  use Stix.V21.Object,
    type: "tool",
    required: [name: :string],
    optional: [
      description: :string,
      tool_types: {:list, {:open_vocab, "tool-type-ov"}},
      aliases: {:list, :string},
      kill_chain_phases: {:list, {:struct, Stix.V21.KillChainPhase}},
      tool_version: :string
    ]
end
