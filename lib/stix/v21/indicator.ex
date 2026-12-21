defmodule Stix.V21.Indicator do
  @moduledoc """
  A pattern that detects suspicious or malicious activity (section 4.7).

  `pattern` is kept as text and is not parsed. See `Stix.Pattern.parse/1` for that.

      iex> {:ok, indicator} =
      ...>   Stix.V21.Indicator.new(
      ...>     pattern: "[ipv4-addr:value = '198.51.100.3']",
      ...>     pattern_type: "stix",
      ...>     valid_from: ~U[2016-01-01 00:00:00Z]
      ...>   )
      iex> to_string(indicator.valid_from)
      "2016-01-01T00:00:00Z"
  """

  alias Stix.V21.Schema

  use Stix.V21.Object,
    type: "indicator",
    required: [
      pattern: :string,
      pattern_type: {:open_vocab, "pattern-type-ov"},
      valid_from: :timestamp
    ],
    optional: [
      name: :string,
      description: :string,
      indicator_types: {:list, {:open_vocab, "indicator-type-ov"}},
      pattern_version: :string,
      valid_until: :timestamp,
      kill_chain_phases: {:list, {:struct, Stix.V21.KillChainPhase}}
    ]

  @impl true
  def validate(%__MODULE__{} = indicator),
    do: Schema.strictly_after(indicator, :valid_until, :valid_from)
end
