defmodule Stix.V21.Identity do
  @moduledoc """
  An individual, organization, group, or class of them (section 4.5).

      iex> {:ok, identity} = Stix.V21.Identity.new(name: "ACME", identity_class: "organization")
      iex> {identity.type, identity.spec_version, identity.name}
      {"identity", "2.1", "ACME"}
  """

  use Stix.V21.Object,
    type: "identity",
    required: [name: :string],
    optional: [
      description: :string,
      roles: {:list, :string},
      identity_class: {:open_vocab, "identity-class-ov"},
      sectors: {:list, {:open_vocab, "industry-sector-ov"}},
      contact_information: :string
    ]
end
