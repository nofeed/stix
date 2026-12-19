defmodule Stix.V21.Campaign do
  @moduledoc """
  A set of malicious activities over a period of time against specific targets (section 4.2).

      iex> Stix.V21.Campaign.new!(name: "Glass Gazelle", objective: "Espionage").objective
      "Espionage"
  """

  alias Stix.V21.Schema

  use Stix.V21.Object,
    type: "campaign",
    required: [name: :string],
    optional: [
      description: :string,
      aliases: {:list, :string},
      first_seen: :timestamp,
      last_seen: :timestamp,
      objective: :string
    ]

  @impl true
  def validate(%__MODULE__{} = campaign), do: Schema.not_before(campaign, :last_seen, :first_seen)
end
