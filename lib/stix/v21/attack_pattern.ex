defmodule Stix.V21.AttackPattern do
  @moduledoc """
  A way adversaries attempt to compromise targets (section 4.1).

  External references with the source name `capec` need an id like `CAPEC-163`.

      iex> Stix.V21.AttackPattern.new!(name: "Spear Phishing").name
      "Spear Phishing"
  """

  alias Stix.Error
  alias Stix.V21.ExternalReference

  use Stix.V21.Object,
    type: "attack-pattern",
    required: [name: :string],
    optional: [
      description: :string,
      aliases: {:list, :string},
      kill_chain_phases: {:list, {:struct, Stix.V21.KillChainPhase}}
    ]

  @impl true
  def validate(%__MODULE__{external_references: references}) do
    case Enum.find_index(references || [], &invalid_capec?/1) do
      nil -> :ok
      index -> Error.new({:expected, :capec_id}, ["external_references", index, "external_id"])
    end
  end

  defp invalid_capec?(%ExternalReference{source_name: "capec", external_id: id}),
    do: is_nil(id) or not String.match?(id, ~r/\ACAPEC-[0-9]+\z/)

  defp invalid_capec?(%ExternalReference{}), do: false
end
