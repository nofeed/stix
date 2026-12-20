defmodule Stix.V21.IntrusionSet do
  @moduledoc """
  Adversarial behaviors and resources believed to be run by one organization (section 4.9).

      iex> Stix.V21.IntrusionSet.new!(name: "Bobcat Breakin", goals: ["extortion"]).goals
      ["extortion"]
  """

  alias Stix.V21.Schema

  use Stix.V21.Object,
    type: "intrusion-set",
    required: [name: :string],
    optional: [
      description: :string,
      aliases: {:list, :string},
      first_seen: :timestamp,
      last_seen: :timestamp,
      goals: {:list, :string},
      resource_level: {:open_vocab, "attack-resource-level-ov"},
      primary_motivation: {:open_vocab, "attack-motivation-ov"},
      secondary_motivations: {:list, {:open_vocab, "attack-motivation-ov"}}
    ]

  @impl true
  def validate(%__MODULE__{} = set), do: Schema.not_before(set, :last_seen, :first_seen)
end
