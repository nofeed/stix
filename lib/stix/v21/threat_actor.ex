defmodule Stix.V21.ThreatActor do
  @moduledoc """
  An individual, group or organization acting with malicious intent (section 4.17).

      iex> Stix.V21.ThreatActor.new!(name: "Evil Org", roles: ["director"]).roles
      ["director"]
  """

  alias Stix.V21.Schema

  use Stix.V21.Object,
    type: "threat-actor",
    required: [name: :string],
    optional: [
      description: :string,
      threat_actor_types: {:list, {:open_vocab, "threat-actor-type-ov"}},
      aliases: {:list, :string},
      first_seen: :timestamp,
      last_seen: :timestamp,
      roles: {:list, {:open_vocab, "threat-actor-role-ov"}},
      goals: {:list, :string},
      sophistication: {:open_vocab, "threat-actor-sophistication-ov"},
      resource_level: {:open_vocab, "attack-resource-level-ov"},
      primary_motivation: {:open_vocab, "attack-motivation-ov"},
      secondary_motivations: {:list, {:open_vocab, "attack-motivation-ov"}},
      personal_motivations: {:list, {:open_vocab, "attack-motivation-ov"}}
    ]

  @impl true
  def validate(%__MODULE__{} = actor), do: Schema.not_before(actor, :last_seen, :first_seen)
end
