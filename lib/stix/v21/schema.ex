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
  @callback new(Enumerable.t()) :: {:ok, struct()} | {:error, Error.t()}
  @callback decode(map() | struct()) :: {:ok, struct()} | {:error, Error.t()}

  @doc "Checks the constraints that involve more than one property."
  @callback validate(struct()) :: :ok | {:error, Error.t()}

  defmacro __using__(opts) do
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

      @doc "Builds and validates a struct from Elixir values."
      @impl true
      @spec new(Enumerable.t()) :: {:ok, t()} | {:error, Stix.Error.t()}
      def new(attributes), do: Schema.new(__MODULE__, attributes)

      @doc "Like `new/1`, but raises `Stix.Error`."
      @spec new!(Enumerable.t()) :: t()
      def new!(attributes), do: attributes |> new() |> Stix.Error.unwrap!()

      @doc "Validates decoded JSON (a map with string keys) into a struct."
      @impl true
      @spec decode(map() | struct()) :: {:ok, t()} | {:error, Stix.Error.t()}
      def decode(value), do: Schema.decode(__MODULE__, value)

      @doc "Like `decode/1`, but raises `Stix.Error`."
      @spec decode!(map() | struct()) :: t()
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
  @spec new(module(), Enumerable.t()) :: {:ok, struct()} | {:error, Error.t()}
  def new(module, attributes) do
    defaults = struct(module)
    attributes = for {name, value} <- attributes, value != nil, into: %{}, do: {name, value}

    with [] <- Map.keys(attributes) -- Map.keys(defaults),
         {:ok, map} <- defaults |> Map.merge(attributes) |> checked_map(),
         {:ok, built} <- module.decode(map),
         :ok <- check_reserved(built) do
      {:ok, built}
    else
      [name | _] -> Error.new(:unknown_property, [to_string(name)])
      {:error, error} -> {:error, error}
    end
  end

  # Names that conforming content cannot use for custom properties (sections 3.2
  # and 3.8). `defanged` is a real property of cyber-observables, which are
  # still unsupported.
  @spec reserved(module()) :: [String.t()]
  def reserved(Stix.V21.Unsupported), do: @reserved
  def reserved(_module), do: ["defanged" | @reserved]

  @spec decode(module(), term()) :: {:ok, struct()} | {:error, Error.t()}
  def decode(module, %_{} = struct) do
    with {:ok, map} <- checked_map(struct), do: decode(module, map)
  end

  def decode(module, %{} = map) do
    properties = module.__properties__()
    custom = Map.drop(map, names(properties))

    with {:ok, fields} <- cast_properties(properties, map),
         {:ok, _names} <- custom_names(custom),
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

    for {name, value} <- fields, value != nil, into: custom, do: {Atom.to_string(name), value}
  end

  # Like `to_map/1`, for structs that are about to be validated: what is in
  # `custom` must not replace a property.
  @spec checked_map(struct()) :: {:ok, %{String.t() => term()}} | {:error, Error.t()}
  def checked_map(%_{} = struct) do
    custom = Map.get(struct, :custom, %{})
    standard = for name <- Map.keys(struct) -- [:__struct__, :custom], do: Atom.to_string(name)

    with true <- is_map(custom) and Enum.all?(Map.keys(custom), &is_binary/1),
         nil <- Enum.find(standard, &is_map_key(custom, &1)) do
      {:ok, to_map(struct)}
    else
      false -> Error.new({:expected, :map_with_string_keys}, ["custom"])
      name -> Error.new(:standard_property, ["custom", name])
    end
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

    with nil <- Enum.find(reserved(module), &is_map_key(custom, &1)),
         {:ok, _} <- Property.collect(nested, &collect_reserved/1) do
      :ok
    else
      {:error, error} -> {:error, error}
      name -> Error.new(:reserved, ["custom", name])
    end
  end

  defp collect_reserved(values) do
    Property.collect(values, &with(:ok <- check_reserved(&1), do: {:ok, &1}))
  end

  defp names(properties), do: for({name, _, _} <- properties, do: Atom.to_string(name))

  defp custom_names(custom) do
    custom
    |> Enum.map(fn {name, _value} -> {name, name} end)
    |> Property.collect(fn name ->
      if Property.name?(name), do: {:ok, name}, else: Error.new({:expected, :property_name})
    end)
  end

  # Compile-time helpers for `__using__/1`.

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
