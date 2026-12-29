defmodule Stix.V21.Observable do
  @moduledoc """
  The values that cyber-observables stand for, such as an address or a hash of a
  file, in the shape that `Stix.Pattern.values/1` gives them for patterns.
  """

  alias Stix.Error
  alias Stix.V21.{DomainName, EmailAddr, File, IPv4Addr, IPv6Addr, ObservableSchema, URL}

  # The cyber-observables that stand for their `value`.
  @valued %{
    "domain-name" => DomainName,
    "email-addr" => EmailAddr,
    "ipv4-addr" => IPv4Addr,
    "ipv6-addr" => IPv6Addr,
    "url" => URL
  }
  @valued_modules Map.values(@valued)

  @doc """
  Returns the values that a cyber-observable stands for, as
  `{object_type, path, value}`.

  An address, domain name or URL gives its `value`, unless it is defanged:

      iex> address = Stix.V21.IPv4Addr.new!(value: "198.51.100.3")
      iex> Stix.V21.Observable.values(address)
      [{"ipv4-addr", ["value"], "198.51.100.3"}]

      iex> Stix.V21.Observable.values(Stix.V21.IPv6Addr.new!(value: "2001:db8::1"))
      [{"ipv6-addr", ["value"], "2001:db8::1"}]

      iex> Stix.V21.Observable.values(Stix.V21.DomainName.new!(value: "example.com"))
      [{"domain-name", ["value"], "example.com"}]

      iex> Stix.V21.Observable.values(Stix.V21.URL.new!(value: "https://example.com/a"))
      [{"url", ["value"], "https://example.com/a"}]

      iex> Stix.V21.Observable.values(Stix.V21.EmailAddr.new!(value: "a@example.com"))
      [{"email-addr", ["value"], "a@example.com"}]

      iex> Stix.V21.Observable.values(Stix.V21.DomainName.new!(value: "evil[.]com", defanged: true))
      []

  A file gives each of its hashes: MD5, SHA-1, SHA-256 and SHA-512 first, in
  that order, then the other names in sorted order. A defanged file gives them
  too, because a hash cannot be defanged. Its name is not a value:

      iex> file =
      ...>   Stix.V21.File.new!(
      ...>     name: "invoice.pdf",
      ...>     hashes: %{
      ...>       "SHA-256" => "841a8921140aba50671ebb0770fecc4ee308c4952cfeff8de154ab14eeef4649",
      ...>       "MD5" => "79054025255fb1a26e4bc422aef54eb4"
      ...>     }
      ...>   )
      iex> Stix.V21.Observable.values(file)
      [
        {"file", ["hashes", "MD5"], "79054025255fb1a26e4bc422aef54eb4"},
        {"file", ["hashes", "SHA-256"], "841a8921140aba50671ebb0770fecc4ee308c4952cfeff8de154ab14eeef4649"}
      ]

      iex> Stix.V21.Observable.values(Stix.V21.File.new!(name: "invoice.pdf"))
      []

  Any other object gives `[]`.
  """
  @spec values(struct()) :: [{object_type :: String.t(), Stix.Pattern.path(), String.t()}]
  def values(%module{defanged: true}) when module in @valued_modules, do: []

  def values(%module{type: type, value: value}) when module in @valued_modules,
    do: [{type, ["value"], value}]

  def values(%File{hashes: %{} = hashes}),
    do:
      for(
        name <- ObservableSchema.hash_names(hashes),
        do: {"file", ["hashes", name], hashes[name]}
      )

  def values(_object), do: []

  @doc """
  Builds the cyber-observable that one value stands for, from what
  `Stix.Pattern.values/1` or `values/1` gives.

      iex> {:ok, address} = Stix.V21.Observable.new("ipv4-addr", ["value"], "198.51.100.3")
      iex> address == Stix.V21.IPv4Addr.new!(value: "198.51.100.3")
      true

      iex> {:ok, file} = Stix.V21.Observable.new("file", ["hashes", "MD5"], "79054025255fb1a26e4bc422aef54eb4")
      iex> file.hashes
      %{"MD5" => "79054025255fb1a26e4bc422aef54eb4"}

  Values of the five types with a `value`, and file hashes, are the ones it
  builds from. Others are an error with the reason `:unsupported_value`:

      iex> {:error, error} = Stix.V21.Observable.new("file", ["name"], "invoice.pdf")
      iex> {error.reason, error.path}
      {:unsupported_value, ["file", "name"]}
  """
  @spec new(String.t(), Stix.Pattern.path(), String.t()) :: {:ok, struct()} | {:error, Error.t()}
  def new(object_type, ["value"], value) when is_map_key(@valued, object_type),
    do: @valued[object_type].new(value: value)

  def new("file", ["hashes", name], value), do: File.new(hashes: %{name => value})
  def new(object_type, path, _value), do: Error.new(:unsupported_value, [object_type | path])
end
