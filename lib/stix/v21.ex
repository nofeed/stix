defmodule Stix.V21 do
  @moduledoc """
  STIX 2.1 objects, decoded from maps by their `"type"`.

  Use `Stix.decode/1` for JSON text.
  """

  alias Stix.Error

  alias Stix.V21.{
    AttackPattern,
    Bundle,
    Campaign,
    CustomObject,
    DomainName,
    EmailAddr,
    ExtensionDefinition,
    File,
    Identity,
    Indicator,
    IntrusionSet,
    IPv4Addr,
    IPv6Addr,
    Malware,
    MarkingDefinition,
    Relationship,
    Report,
    Schema,
    Sighting,
    ThreatActor,
    Tool,
    Unsupported,
    URL,
    Vulnerability
  }

  # Every type with a module of its own. Expanding the aliases as if inside a
  # function avoids a compile-time dependency on each module.
  @modules quote(
             do: [
               {"attack-pattern", AttackPattern},
               {"bundle", Bundle},
               {"campaign", Campaign},
               {"domain-name", DomainName},
               {"email-addr", EmailAddr},
               {"extension-definition", ExtensionDefinition},
               {"file", File},
               {"identity", Identity},
               {"indicator", Indicator},
               {"intrusion-set", IntrusionSet},
               {"ipv4-addr", IPv4Addr},
               {"ipv6-addr", IPv6Addr},
               {"malware", Malware},
               {"marking-definition", MarkingDefinition},
               {"relationship", Relationship},
               {"report", Report},
               {"sighting", Sighting},
               {"threat-actor", ThreatActor},
               {"tool", Tool},
               {"url", URL},
               {"vulnerability", Vulnerability}
             ]
           )
           |> Macro.expand_literals(%{__ENV__ | function: {:decode, 1}})
           |> Map.new()

  @type t ::
          unquote(
            Enum.reduce(Map.values(@modules), quote(do: Unsupported.t()), fn module, union ->
              quote(do: unquote(module).t() | unquote(union))
            end)
          )

  @doc false
  @spec modules() :: %{String.t() => module()}
  def modules, do: @modules

  @doc false
  @spec modelled?(String.t()) :: boolean()
  def modelled?(type), do: is_map_key(@modules, type)

  @doc """
  Validates decoded JSON into the struct for its type.

  Types that are not modelled yet become `Stix.V21.Unsupported`. An object of a
  custom type does too, but the objects of a bundle get the custom types in the
  application environment, as with `Stix.V21.Bundle.decode/1` (see
  `Stix.V21.CustomObject`). Also takes a struct, to validate it again after
  updating it directly.

      iex> {:error, error} = Stix.V21.decode(%{"id" => "identity--1"})
      iex> {error.reason, error.path}
      {:required, ["type"]}
  """
  @spec decode(term()) :: {:ok, t()} | {:error, Error.t()}
  def decode(%module{} = struct) do
    if CustomObject.custom?(module),
      do: module.decode(struct),
      else: with({:ok, map} <- Schema.checked_map(struct), do: decode(map))
  end

  for {type, module} <- @modules do
    def decode(%{"type" => unquote(type)} = map), do: unquote(module).decode(map)
  end

  def decode(value), do: Unsupported.from_map(value)

  @doc "Like `decode/1`, but raises `Stix.Error`."
  @spec decode!(term()) :: t()
  def decode!(value), do: value |> decode() |> Error.unwrap!()
end
