defmodule Stix.V21.ObservableSchema do
  @moduledoc false
  # What every cyber-observable object shares (section 6): the common properties
  # that apply to it, and identifiers computed from its content (section 2.9).
  #
  #     use Stix.V21.ObservableSchema, type: "url", id_from: [:value], required: [...]

  alias Stix.{CanonicalJSON, Error, Identifier}
  alias Stix.V21.{GranularMarking, Object, Property, Schema}

  # The hashes that are preferred, first to last, over the other names in sorted
  # order.
  @preferred_hashes ["MD5", "SHA-1", "SHA-256", "SHA-512"]

  @not_applicable ~w(
    created modified created_by_ref revoked labels confidence lang external_references
  )

  defmacro __using__(opts) do
    opts = Schema.expand_aliases(opts, __CALLER__)

    quote bind_quoted: [opts: opts] do
      alias Stix.V21.ObservableSchema

      use Stix.V21.Schema, ObservableSchema.properties(opts)

      @id_from Keyword.fetch!(opts, :id_from)

      @doc """
      Builds and validates a new object from Elixir values.

      Attribute names are atoms, and `nil` means absent. `spec_version` is added,
      and so is `id`, which is computed from #{Enum.map_join(@id_from, ", ", &"`#{&1}`")}:
      the same content always gets the same identifier. A given `id` that is a
      UUIDv5 has to be that one. Custom properties go in `custom`, a map with
      string keys.
      """
      def new(attributes), do: ObservableSchema.new(__MODULE__, @id_from, Map.new(attributes))

      @impl true
      def decode(value), do: ObservableSchema.decode(__MODULE__, value)

      @impl true
      def deviations(object), do: ObservableSchema.deviations(object, @id_from)
    end
  end

  @spec properties(keyword()) :: keyword()
  def properties(opts) do
    properties =
      Object.properties([except: @not_applicable, allow_reserved: ["defanged"]] ++ opts)

    {spec_version, required} = Keyword.pop!(properties[:required], :spec_version)
    optional = properties[:optional] ++ [spec_version: spec_version, defanged: :boolean]
    Keyword.merge(properties, required: required, optional: optional)
  end

  @spec new(module(), [atom()], map()) :: {:ok, struct()} | {:error, Error.t()}
  def new(module, id_from, attributes) do
    # The identifier can only be computed once the rest is valid.
    generated = %{id: Identifier.generate(struct(module).type), spec_version: "2.1"}

    with {:ok, object} <- Schema.new(module, attributes, generated),
         {:ok, id} <- computed_id(object, id_from) do
      cond do
        attributes[:id] == nil -> {:ok, %{object | id: id}}
        mismatch?(object.id, id) -> Error.new({:expected, {:const, id}}, ["id"])
        true -> {:ok, object}
      end
    end
  end

  @spec decode(module(), term()) :: {:ok, struct()} | {:error, Error.t()}
  def decode(module, value) do
    with {:ok, object} <- Schema.decode(module, value),
         :ok <- GranularMarking.check_selectors(object, object.granular_markings),
         do: {:ok, object}
  end

  @doc "Lists the identifier if it is a UUIDv5 that the content does not give."
  @spec deviations(struct(), [atom()]) :: [{Error.path(), String.t()}]
  def deviations(object, id_from) do
    case computed_id(object, id_from) do
      {:ok, id} -> if mismatch?(object.id, id), do: [{["id"], object.id}], else: []
      # Decoding also takes maps with values that are not JSON.
      {:error, _error} -> []
    end
  end

  @doc "Checks the format of `value`, unless the object is defanged."
  @spec check_value(struct(), Property.type()) :: :ok | {:error, Error.t()}
  def check_value(%{defanged: true, value: ""}, _type), do: Error.new(:empty, ["value"])
  def check_value(%{defanged: true}, _type), do: :ok

  def check_value(%{value: value}, type),
    do: with({:ok, _} <- Property.collect([{"value", value}], &Property.cast(type, &1)), do: :ok)

  # Identifiers of other versions are allowed. The case of the digits does not matter.
  defp mismatch?(id, computed),
    do: Identifier.version(id) == 5 and String.downcase(id) != computed

  defp computed_id(object, id_from) do
    content =
      for name <- id_from,
          value = Map.fetch!(object, name),
          value != nil,
          into: %{},
          do: {Atom.to_string(name), contribution(name, value)}

    # Encoding turns nested structs, such as predefined extensions, into JSON.
    with {:ok, json} <- Schema.encode(content),
         do:
           {:ok,
            Identifier.generate(object.type, json |> JSON.decode!() |> CanonicalJSON.encode())}
  end

  # Only one hash contributes: the first in the order of hash_names/1.
  defp contribution(:hashes, hashes), do: Map.take(hashes, [hd(hash_names(hashes))])
  defp contribution(_name, value), do: value

  @doc false
  @spec hash_names(%{String.t() => String.t()}) :: [String.t()]
  def hash_names(hashes) do
    {preferred, others} = hashes |> Map.keys() |> Enum.split_with(&(&1 in @preferred_hashes))
    Enum.filter(@preferred_hashes, &(&1 in preferred)) ++ Enum.sort(others)
  end
end
