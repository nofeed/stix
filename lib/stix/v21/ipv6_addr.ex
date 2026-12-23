defmodule Stix.V21.IPv6Addr do
  @moduledoc """
  One or more IPv6 addresses, in CIDR notation (section 6.9).

  The identifier is computed from the text of the address, so two ways to write
  the same address have different ones.

      iex> Stix.V21.IPv6Addr.new!(value: "2001:0db8::/96").id
      "ipv6-addr--084d3b4c-7785-568a-a569-0c61c95754ab"
  """

  use Stix.V21.ObservableSchema,
    type: "ipv6-addr",
    id_from: [:value],
    required: [value: :string],
    optional: [
      resolves_to_refs: {:list, {:identifier, {:only, ["mac-addr"]}}},
      belongs_to_refs: {:list, {:identifier, {:only, ["autonomous-system"]}}}
    ]

  @impl true
  def validate(%__MODULE__{} = address), do: ObservableSchema.check_value(address, :ipv6_address)
end
