defmodule Stix.V21.Schema do
  @moduledoc false
  # Turns a property table into a struct with validation and JSON encoding.
  #
  #     use Stix.V21.Schema, required: [name: :string], optional: [url: :url]
  #
  # `new/1`, `decode/1` and new versions all validate through `decode/2` below.
  # Properties outside the table are kept, as they are, in the `custom` field.

  alias Stix.{Error, Timestamp}
  alias Stix.V21.Property

  @reserved ~w(severity username phone_number action)

  @type property :: {atom(), :required | :optional, Property.type()}

  @callback __properties__() :: [property()]
  @callback decode(term()) :: {:ok, struct()} | {:error, Error.t()}

  @doc "Checks the constraints that involve more than one property."
  @callback validate(struct()) :: :ok | {:error, Error.t()}

  defmacro __using__(opts) do
    opts = expand_aliases(opts, __CALLER__)

    quote bind_quoted: [opts: opts] do
      alias Stix.V21.Schema

      @behaviour Schema

      properties = Schema.properties(opts)

      @enforce_keys Schema.enforced(properties)
      defstruct Schema.fields(properties)

      @type t :: unquote(Schema.typespec(properties))

      @doc false
      @impl true
      def __properties__, do: unquote(Macro.escape(properties))

      @doc """
      Builds and validates a struct from Elixir values.

      Attribute names are atoms, and `nil` means absent. Nested values are
      structs, or maps with string keys as in JSON. Custom properties go in
      `custom`, a map with string keys.
      """
      @spec new(Enumerable.t()) :: {:ok, t()} | {:error, Stix.Error.t()}
      def new(attributes), do: Schema.new(__MODULE__, Map.new(attributes))

      @doc "Like `new/1`, but raises `Stix.Error`."
      @spec new!(Enumerable.t()) :: t()
      def new!(attributes), do: attributes |> new() |> Stix.Error.unwrap!()

      @doc """
      Validates decoded JSON (a map with string keys) into a struct.

      Also takes a struct, to validate it again after updating it directly.
      """
      @impl true
      @spec decode(term()) :: {:ok, t()} | {:error, Stix.Error.t()}
      def decode(value), do: Schema.decode(__MODULE__, value)

      @doc "Like `decode/1`, but raises `Stix.Error`."
      @spec decode!(term()) :: t()
      def decode!(value), do: value |> decode() |> Stix.Error.unwrap!()

      @doc false
      @impl true
      def validate(_struct), do: :ok

      defoverridable new: 1, decode: 1, validate: 1

      defimpl JSON.Encoder do
        def encode(struct, encoder), do: struct |> Schema.to_map() |> encoder.(encoder)
      end
    end
  end

  # Building is strict about `custom` at every level, while decoding keeps what
  # it is given. The objects of a bundle are exempt: they may be someone else's.
  # `generated` has the values of attributes that are absent.
  @spec new(module(), map(), map()) :: {:ok, struct()} | {:error, Error.t()}
  def new(module, attributes, generated \\ %{}) do
    present = Map.reject(attributes, fn {_name, value} -> value == nil end)

    with :ok <- check_attribute_names(module, attributes),
         {:ok, map} <- module |> struct(generated) |> struct(present) |> checked_map(),
         {:ok, built} <- module.decode(map),
         :ok <- check_reserved(built),
         do: {:ok, built}
  end

  defp check_attribute_names(module, attributes) do
    known = [:custom | for({name, _, _} <- module.__properties__(), do: name)]

    case Map.keys(attributes) -- known do
      [] -> :ok
      [name | _] when is_atom(name) -> Error.new(:unknown_property, [Atom.to_string(name)])
      _names -> Error.new({:expected, :atom_keys})
    end
  end

  # Names that conforming content cannot use for custom properties (sections 3.2
  # and 3.8). `defanged` is a real property of cyber-observables, which are
  # still unsupported.
  @spec reserved(module()) :: [String.t()]
  def reserved(Stix.V21.Unsupported), do: @reserved

  # The common properties that do not apply to it (section 7.2.1.1).
  def reserved(Stix.V21.MarkingDefinition),
    do: ~w(modified revoked labels confidence lang defanged) ++ @reserved

  def reserved(_module), do: ["defanged" | @reserved]

  @spec decode(module(), term()) :: {:ok, struct()} | {:error, Error.t()}
  def decode(module, %_{} = struct) do
    with {:ok, map} <- checked_map(struct), do: decode(module, map)
  end

  def decode(module, %{} = map) do
    properties = module.__properties__()
    custom = Map.drop(map, for({name, _, _} <- properties, do: Atom.to_string(name)))

    with :ok <- check_string_keys(map),
         {:ok, fields} <- cast_properties(properties, map),
         :ok <- check_custom_names(module, custom),
         struct = struct!(module, [{:custom, custom} | fields]),
         :ok <- module.validate(struct) do
      {:ok, struct}
    end
  end

  def decode(_module, _value), do: Error.new({:expected, :object})

  # The JSON properties of a struct. Nested structs are left as they are.
  @spec to_map(struct()) :: %{String.t() => term()}
  def to_map(%_{} = struct) do
    {custom, fields} = struct |> Map.from_struct() |> Map.pop(:custom, %{})

    Map.merge(
      custom,
      for({name, value} <- fields, value != nil, into: %{}, do: {Atom.to_string(name), value})
    )
  end

  @spec encode(struct()) :: {:ok, String.t()} | {:error, Error.t()}
  def encode(object) do
    {:ok, JSON.encode!(object)}
  rescue
    # The standard library only has a raising encoder. These are its two errors,
    # invalid UTF-8 and a value with no JSON representation, and that of a
    # `custom` that is not a map.
    exception in [ErlangError, Protocol.UndefinedError, BadMapError] ->
      Error.new({:not_encodable, exception})
  end

  # Like `to_map/1`, for structs that are about to be validated: what is in
  # `custom` must not replace a property.
  @spec checked_map(struct()) :: {:ok, %{String.t() => term()}} | {:error, Error.t()}
  def checked_map(%module{} = struct) do
    {custom, fields} = struct |> Map.from_struct() |> Map.pop(:custom, %{})

    with :ok <- check_string_keys(custom, ["custom"]),
         :ok <-
           check_names(custom, Enum.map(Map.keys(fields), &Atom.to_string/1), :standard_property),
         :ok <- check_custom_names(module, custom, ["custom"]),
         do: {:ok, to_map(struct)}
  end

  @spec check_string_keys(term(), Error.path()) :: :ok | {:error, Error.t()}
  def check_string_keys(value, path \\ []) do
    if Property.string_keys?(value),
      do: :ok,
      else: Error.new({:expected, :map_with_string_keys}, path)
  end

  # `later` must not be earlier than `earlier`, when both are present.
  @spec not_before(struct(), atom(), atom()) :: :ok | {:error, Error.t()}
  def not_before(struct, later, earlier),
    do: order(struct, later, earlier, :not_before, [:eq, :gt])

  # `later` must be strictly later than `earlier`, when both are present.
  @spec strictly_after(struct(), atom(), atom()) :: :ok | {:error, Error.t()}
  def strictly_after(struct, later, earlier), do: order(struct, later, earlier, :after, [:gt])

  defp order(struct, later, earlier, reason, allowed) do
    with %{^later => %Timestamp{} = a, ^earlier => %Timestamp{} = b} <- struct,
         false <- Timestamp.compare(a, b) in allowed do
      Error.new({reason, Atom.to_string(earlier)}, [Atom.to_string(later)])
    else
      _ -> :ok
    end
  end

  defp cast_properties(properties, map) do
    properties
    |> Enum.map(fn {name, presence, type} ->
      key = Atom.to_string(name)
      {key, {name, presence, type, Map.fetch(map, key)}}
    end)
    |> Property.collect(&cast_property/1)
  end

  defp cast_property({_name, :required, _type, :error}), do: Error.new(:required)
  defp cast_property({name, :optional, _type, :error}), do: {:ok, {name, nil}}

  defp cast_property({name, _presence, type, {:ok, value}}),
    do: with({:ok, value} <- Property.cast(type, value), do: {:ok, {name, value}})

  defp check_reserved(%module{custom: custom} = struct) do
    nested =
      for {name, _presence, {:list, {:struct, type}}} when type != Stix.V21 <-
            module.__properties__(),
          values = Map.fetch!(struct, name),
          do: {Atom.to_string(name), Enum.with_index(values, &{&2, &1})}

    with :ok <- check_names(custom, reserved(module), :reserved),
         {:ok, _nested} <- Property.collect(nested, &collect_reserved/1),
         do: :ok
  end

  defp collect_reserved(values) do
    Property.collect(values, &with(:ok <- check_reserved(&1), do: {:ok, &1}))
  end

  defp check_names(custom, forbidden, reason) do
    case Enum.find(forbidden, &is_map_key(custom, &1)) do
      nil -> :ok
      name -> Error.new(reason, ["custom", name])
    end
  end

  # Unsupported objects keep every property, whatever its name.
  defp check_custom_names(module, custom, path \\ [])
  defp check_custom_names(Stix.V21.Unsupported, _custom, _path), do: :ok

  defp check_custom_names(_module, custom, path) do
    case Enum.find(Map.keys(custom), &(not Property.name?(&1))) do
      nil -> :ok
      name -> Error.new({:expected, :property_name}, path ++ [name])
    end
  end

  # Compile-time helpers for `__using__/1`.

  # Modules in a property table are only used at run time. Expanding them as if
  # inside a function avoids a compile-time dependency on each.
  @spec expand_aliases(Macro.t(), Macro.Env.t()) :: Macro.t()
  def expand_aliases(opts, env),
    do: Macro.expand_literals(opts, %{env | function: {:__properties__, 0}})

  @spec properties(keyword()) :: [property()]
  def properties(opts) do
    for presence <- [:required, :optional],
        {name, type} <- Keyword.get(opts, presence, []),
        do: {name, presence, type}
  end

  @spec enforced([property()]) :: [atom()]
  def enforced(properties) do
    for {name, :required, type} <- properties, default(type) == nil, do: name
  end

  @spec fields([property()]) :: keyword()
  def fields(properties) do
    for({name, _presence, type} <- properties, do: {name, default(type)}) ++ [custom: %{}]
  end

  @spec typespec([property()]) :: Macro.t()
  def typespec(properties) do
    fields =
      for {name, presence, type} <- properties do
        case presence do
          :required -> {name, Property.typespec(type)}
          :optional -> {name, quote(do: unquote(Property.typespec(type)) | nil)}
        end
      end

    custom = quote(do: %{String.t() => term()})
    quote(do: %__MODULE__{unquote_splicing(fields ++ [custom: custom])})
  end

  defp default({:const, value}), do: value
  defp default(_type), do: nil
end
