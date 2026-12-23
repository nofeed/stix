defmodule Stix.V21.DomainName do
  @moduledoc """
  A network domain name (section 6.4).

      iex> alias Stix.V21.{DomainName, IPv4Addr}
      iex> address = IPv4Addr.new!(value: "198.51.100.3")
      iex> {:ok, domain} = DomainName.new(value: "example.com", resolves_to_refs: [address.id])
      iex> domain.id
      "domain-name--bedb4899-d24b-5401-bc86-8f6b4cc18ec7"
  """

  use Stix.V21.ObservableSchema,
    type: "domain-name",
    id_from: [:value],
    required: [value: :string],
    optional: [
      resolves_to_refs: {:list, {:identifier, {:only, ["ipv4-addr", "ipv6-addr", "domain-name"]}}}
    ]

  @impl true
  def validate(%__MODULE__{} = domain), do: ObservableSchema.check_value(domain, :domain_name)
end
