defmodule Stix.V21.IPv4Addr do
  @moduledoc """
  One or more IPv4 addresses, in CIDR notation (section 6.8).

  The same address always gets the same identifier:

      iex> {:ok, address} = Stix.V21.IPv4Addr.new(value: "198.51.100.3")
      iex> address.id
      "ipv4-addr--28bb3599-77cd-5a82-a950-b5bc3caf07c4"

  A `defanged` address can be any text:

      iex> Stix.V21.IPv4Addr.new!(value: "198[.]51[.]100[.]3", defanged: true).value
      "198[.]51[.]100[.]3"
  """

  use Stix.V21.ObservableSchema,
    type: "ipv4-addr",
    id_from: [:value],
    required: [value: :string],
    optional: [
      resolves_to_refs: {:list, {:identifier, {:only, ["mac-addr"]}}},
      belongs_to_refs: {:list, {:identifier, {:only, ["autonomous-system"]}}}
    ]

  @impl true
  def validate(%__MODULE__{} = address), do: ObservableSchema.check_value(address, :ipv4_address)
end
