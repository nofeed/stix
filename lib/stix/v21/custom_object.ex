defmodule Stix.V21.CustomObject do
  @moduledoc """
  Objects of custom types, as structs of their own.

      defmodule MyApp.Favorite do
        use Stix.V21.CustomObject,
          type: "my-favorite-sdo",
          kind: :domain,
          required: [name: :string],
          optional: [some_property_name1: :string]
      end

  `kind` is `:domain` for objects with the common properties of domain and
  relationship objects, which have versions, or `:observable` for those of
  cyber-observables, which also need `id_from`: the properties that their
  identifier is computed from. The property table and `validate/1` work as in
  the types that STIX defines.

  Decoding uses a custom type when its module is in the option `:types` of
  `Stix.decode/2`, `Stix.V21.decode/2` and `Stix.V21.Bundle.decode/2`, or else
  in the application environment:

      config :stix, custom_types: [MyApp.Favorite]

  The option replaces the list in the environment. Objects of other types that
  STIX does not model stay `Stix.V21.Unsupported`.

  The module implements the protocols `JSON.Encoder` and `Stix.Versioned`, so
  it must be compiled before they are consolidated. In a script, consolidation
  happens in `Mix.install/2`, before the module exists: pass
  `consolidate_protocols: false` to it.
  """

  alias Stix.Error
  alias Stix.V21

  @doc "The type name of the objects."
  @callback __custom_type__() :: String.t()

  defmacro __using__(opts) do
    {kind, opts} = Keyword.pop!(opts, :kind)
    type = Keyword.fetch!(opts, :type)

    unless Stix.Identifier.type_name?(type) do
      raise ArgumentError,
            "expected :type to be 3-250 characters of a-z, 0-9 and single hyphens, " <>
              "starting with a letter, got: #{inspect(type)}"
    end

    base =
      case kind do
        :domain ->
          Stix.V21.Object

        :observable ->
          Stix.V21.ObservableSchema

        other ->
          raise ArgumentError,
                "expected :kind to be :domain or :observable, got: #{inspect(other)}"
      end

    quote do
      @behaviour Stix.V21.CustomObject
      use unquote(base), unquote(opts)

      @impl Stix.V21.CustomObject
      def __custom_type__, do: unquote(type)
    end
  end

  @doc false
  @spec custom?(module()) :: boolean()
  def custom?(module), do: function_exported?(module, :__custom_type__, 0)

  @doc false
  # The modules of a list by their type. Raises for what is not a custom object
  # module, for a type that STIX models, and for two modules with one type.
  @spec by_type!(term()) :: %{String.t() => module()}
  def by_type!(modules) when is_list(modules) do
    Enum.reduce(modules, %{}, fn module, by_type ->
      type = type!(module)

      cond do
        V21.modelled?(type) ->
          raise ArgumentError, "#{inspect(module)} has the type #{type}, which STIX models"

        is_map_key(by_type, type) ->
          raise ArgumentError,
                "#{inspect(module)} and #{inspect(by_type[type])} both have the type #{type}"

        true ->
          Map.put(by_type, type, module)
      end
    end)
  end

  def by_type!(other),
    do: raise(ArgumentError, "expected :types to be a list of modules, got: #{inspect(other)}")

  defp type!(module) do
    if is_atom(module) and Code.ensure_loaded?(module) and custom?(module),
      do: module.__custom_type__(),
      else:
        raise(
          ArgumentError,
          "expected a module that uses Stix.V21.CustomObject, got: #{inspect(module)}"
        )
  end

  @doc false
  # Decodes an object of one of the custom types, and passes anything else to
  # `other`.
  @spec decode_custom(term(), %{String.t() => module()}, (term() -> result)) :: result
        when result: {:ok, term()} | {:error, Error.t()}
  def decode_custom(%{"type" => type} = map, by_type, _other) when is_map_key(by_type, type),
    do: by_type[type].decode(map)

  def decode_custom(value, _by_type, other), do: other.(value)
end
