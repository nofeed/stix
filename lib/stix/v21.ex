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
  Validates decoded JSON into the struct for its type, with the default options
  of `decode/2`.

  Types that are not modelled yet become `Stix.V21.Unsupported`, unless they are
  custom types in the application environment (see `Stix.V21.CustomObject`).
  Also takes a struct, to validate it again after updating it directly.

      iex> {:error, error} = Stix.V21.decode(%{"id" => "identity--1"})
      iex> {error.reason, error.path}
      {:required, ["type"]}
  """
  @spec decode(term()) :: {:ok, t()} | {:error, Error.t()}
  def decode(value), do: decode(value, [])

  @doc """
  Validates decoded JSON into the struct for its type, with these options:

    * `:extension_definitions`, a list of `Stix.V21.ExtensionDefinition`. The
      extensions whose definition is known must have an `extension_type` that it
      lists. The published TLP 2.0 extension is always known. Nothing is fetched.

    * `:types`, a list of modules of custom types; see `Stix.V21.CustomObject`.
      The default is the list in the application environment.

  A bundle is decoded as `Stix.V21.Bundle.decode/2` does. Options that are not a
  keyword list, and any other option, raise `ArgumentError`.
  """
  @spec decode(term(), extension_definitions: [ExtensionDefinition.t()], types: [module()]) ::
          {:ok, t()} | {:error, Error.t()}
  def decode(value, opts) do
    checked = Bundle.options!(opts, Keyword.delete(Bundle.decode_options(), :mode))

    case value do
      %{"type" => "bundle"} ->
        Bundle.decode(value, opts)

      value when is_struct(value, Bundle) ->
        Bundle.decode(value, opts)

      value ->
        with {:ok, value} <- CustomObject.decode_custom(value, checked[:types]),
             {:ok, object} <- decode_object(value),
             do: Bundle.check_extensions(object, checked[:extension_definitions])
    end
  end

  @doc false
  # Only the types that STIX defines, without checking extensions: for the
  # objects of a bundle, whose options apply to all of them.
  @spec decode_object(term()) :: {:ok, t()} | {:error, Error.t()}
  def decode_object(%module{} = struct) do
    if CustomObject.custom?(module),
      do: module.decode(struct),
      else: with({:ok, map} <- Schema.checked_map(struct), do: decode_object(map))
  end

  for {type, module} <- @modules do
    def decode_object(%{"type" => unquote(type)} = map), do: unquote(module).decode(map)
  end

  def decode_object(value), do: Unsupported.from_map(value)

  @doc "Like `decode/1`, but raises `Stix.Error`."
  @spec decode!(term()) :: t()
  def decode!(value), do: value |> decode() |> Error.unwrap!()
end
