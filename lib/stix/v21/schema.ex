defmodule Stix.V21.Schema do
  @moduledoc false
  # Turns a property table into a struct with validation and JSON encoding.
  #
  #     use Stix.V21.Schema, required: [name: :string], optional: [url: :url]
  #
  # `new/1`, `decode/1` and new versions all validate through `decode/2` below.
  # Properties outside the table are kept, as they are, in the `custom` field.
  # Building rejects those with a reserved name: the names below and those in
  # `except`, but not those in `allow_reserved`.

  alias Stix.{Error, Timestamp}
  alias Stix.V21.Property

  # Names that conforming content cannot use for custom properties (sections 3.2
  # and 3.8).
  @reserved ~w(defanged severity username phone_numbers action)

  @typedoc "The last element is the name in JSON."
  @type property :: {atom(), :required | :optional, Property.type(), String.t()}

  @callback __properties__() :: [property()]
  @callback __reserved__() :: [String.t()]
  @callback decode(term()) :: {:ok, struct()} | {:error, Error.t()}

  @doc "Checks the constraints that involve more than one property."
  @callback validate(struct()) :: :ok | {:error, Error.t()}

  @doc "What decoding accepts in this type but building does not, for `Stix.V21.Vocabulary`."
  @callback deviations(struct()) :: [{Error.path(), String.t()}]

  @doc "Checks what only building and new versions require."
  @callback check_new(struct()) :: :ok | {:error, Error.t()}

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

      @doc false
      @impl true
      def __reserved__, do: unquote(Schema.reserved(opts))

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

      @doc false
      @impl true
      def deviations(_struct), do: []

      @doc false
      @impl true
      def check_new(_struct), do: :ok

      defoverridable new: 1, decode: 1, validate: 1, deviations: 1, check_new: 1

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
         :ok <- check_json_values(built),
         :ok <- check_reserved(built),
         :ok <- check_suffixes(built),
         :ok <- module.check_new(built),
         do: {:ok, built}
  end

  defp check_attribute_names(module, attributes) do
    known = [:custom | for({name, _, _, _} <- module.__properties__(), do: name)]

    case Map.keys(attributes) -- known do
      [] -> :ok
      [name | _] when is_atom(name) -> Error.new(:unknown_property, [Atom.to_string(name)])
      _names -> Error.new({:expected, :atom_keys})
    end
  end

  @spec decode(module(), term()) :: {:ok, struct()} | {:error, Error.t()}
  def decode(module, %_{} = struct) do
    with {:ok, map} <- checked_map(struct), do: decode(module, map)
  end

  def decode(module, %{} = map) do
    properties =
      for {name, presence, type, key} <- module.__properties__(),
          presence == :required or is_map_key(map, key),
          do: {key, {name, type, Map.fetch(map, key)}}

    custom = Map.drop(map, for({key, _property} <- properties, do: key))

    with :ok <- check_string_keys(map),
         {:ok, fields} <- Property.collect(properties, &cast_property/1),
         :ok <- check_custom_names(module, custom),
         struct = Map.merge(module.__struct__(), Map.new([{:custom, custom} | fields])),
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

  defp cast_property({_name, _type, :error}), do: Error.new(:required)

  defp cast_property({name, type, {:ok, value}}),
    do: with({:ok, value} <- Property.cast(type, value), do: {:ok, {name, value}})

  # `created` and `modified` need milliseconds (section 3.2). Only building checks
  # it, because others may write less.
  @spec check_milliseconds(struct(), [atom()]) :: :ok | {:error, Error.t()}
  def check_milliseconds(struct, names) do
    case Enum.find(names, &(not Timestamp.milliseconds?(Map.fetch!(struct, &1)))) do
      nil -> :ok
      name -> Error.new({:expected, :millisecond_timestamp}, [Atom.to_string(name)])
    end
  end

  # What a validated struct can still have that is not JSON: the values of custom
  # properties, extensions and definitions.
  @spec check_json_values(struct()) :: :ok | {:error, Error.t()}
  def check_json_values(%module{custom: custom} = struct) do
    open =
      for {name, _presence, type, key} <- module.__properties__(),
          type == :object or match?({:extensions, _known}, type),
          do: {key, open(type, Map.fetch!(struct, name))}

    with {:ok, _} <-
           Property.collect([{"custom", custom} | open], &Property.cast(:json_value, &1)),
         do: check_nested(struct, fn _type, nested -> check_json_values(nested) end)
  end

  defp check_suffixes(struct) do
    case suffix_violations(struct) do
      [{_path, error} | _] -> {:error, error}
      [] -> check_nested(struct, &check_suffixes/2)
    end
  end

  defp check_suffixes(Stix.V21, _object), do: :ok
  defp check_suffixes(_type, struct), do: check_suffixes(struct)

  @doc false
  # Names in custom properties and extensions, at any depth, whose suffix says
  # what their value is (section 3.1), with the path of the name and the error.
  # Only this struct's own: not those of nested structs. At most the first in
  # each custom property and each extension, because the paths of all of them
  # could take space that grows with the square of the depth.
  @spec suffix_violations(struct()) :: [{Error.path(), Error.t()}]
  def suffix_violations(%module{custom: custom} = struct) do
    # Custom properties sit beside the struct's own, which an encoding can be of.
    # Only the property `extensions` has an extensions type.
    sources =
      case Map.get(struct, :extensions) do
        %{} = extensions ->
          {:extensions, _presence, type, key} =
            List.keyfind!(module.__properties__(), :extensions, 0)

          open = open(type, extensions)
          [{["custom"], custom, struct}, {[key], open, open}]

        _none ->
          [{["custom"], custom, struct}]
      end

    for {path, map, siblings} <- sources,
        {name, value} <- map |> Map.to_list() |> Enum.sort(),
        violation = violation(name, value, Enum.reverse(path), siblings),
        do: violation
  end

  # The first violation at a name or inside its value, or nil. Paths are built
  # reversed, so that the time is proportional to the size of the value.
  # `siblings` are the names beside it, for encodings: a map, or the struct whose
  # custom properties they are.
  defp violation(name, value, rpath, siblings) do
    rpath = [name | rpath]

    case is_binary(name) && suffix(name, value, siblings) do
      {:error, error} ->
        path = Enum.reverse(rpath)
        {path, %{error | path: path ++ error.path}}

      _ok ->
        violation(value, rpath)
    end
  end

  defp violation(%{} = map, rpath) when not is_struct(map) do
    map
    |> Map.to_list()
    |> Enum.sort()
    |> Enum.find_value(fn {name, value} -> violation(name, value, rpath, map) end)
  end

  defp violation([_ | _] = values, rpath) do
    unless List.improper?(values) do
      values
      |> Enum.with_index()
      |> Enum.find_value(fn {value, index} -> violation(value, [index | rpath]) end)
    end
  end

  defp violation(_value, _rpath), do: nil

  defp suffix(name, value, map) do
    cond do
      String.ends_with?(name, "_refs") ->
        Property.cast({:list, {:identifier, {:except, []}}}, value)

      String.ends_with?(name, "_ref") ->
        Property.cast({:identifier, {:except, []}}, value)

      String.ends_with?(name, "_hex") ->
        Property.cast(:hex, value)

      String.ends_with?(name, "_bin") ->
        Property.cast(:binary, value)

      String.ends_with?(name, "_enc") ->
        encoded(String.replace_suffix(name, "_enc", ""), map)

      true ->
        :ok
    end
  end

  # An encoding needs the property that it is the encoding of.
  defp encoded(base, %_{} = struct), do: encoded(base, to_map(struct))

  defp encoded(base, map),
    do: if(is_map_key(map, base), do: :ok, else: Error.new({:without, base}))

  # Predefined extensions are structs, which `check_nested/2` checks.
  defp open({:extensions, known}, %{} = extensions), do: Map.drop(extensions, Map.keys(known))
  defp open(_type, value), do: value

  @doc false
  # Fails unless one of the optional properties is present.
  @spec check_any_optional(struct()) :: :ok | {:error, Error.t()}
  def check_any_optional(%module{} = struct) do
    names = for {name, :optional, _type, _key} <- module.__properties__(), do: name

    if Enum.any?(names, &(Map.fetch!(struct, &1) != nil)),
      do: :ok,
      else: Error.new({:any_of, Enum.map(names, &Atom.to_string/1)})
  end

  defp check_reserved(%module{custom: custom} = struct) do
    with :ok <- check_names(custom, module.__reserved__(), :reserved),
         do: check_nested(struct, &check_reserved/2)
  end

  # The objects of a bundle may be someone else's.
  defp check_reserved(Stix.V21, _object), do: :ok
  defp check_reserved(_type, struct), do: check_reserved(struct)

  # Runs `check` on the type and the value of every nested struct.
  defp check_nested(%module{} = struct, check) do
    nested =
      for {name, _presence, type, key} <- module.__properties__(),
          value = Map.fetch!(struct, name),
          not is_nil(value),
          do: {key, {type, value}}

    with {:ok, _nested} <- Property.collect(nested, &check_value(&1, check)), do: :ok
  end

  defp check_value({{:list, type}, values}, check) do
    values
    |> Enum.with_index(&{&2, {type, &1}})
    |> Property.collect(&check_value(&1, check))
  end

  defp check_value({{:extensions, known}, extensions}, check) do
    for(
      {key, module} <- known,
      is_map_key(extensions, key),
      do: {key, {{:struct, module}, extensions[key]}}
    )
    |> Property.collect(&check_value(&1, check))
  end

  defp check_value({{:struct, type}, struct}, check),
    do: with(:ok <- check.(type, struct), do: {:ok, struct})

  defp check_value({_type, value}, _check), do: {:ok, value}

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
        do: {name, presence, type, Atom.to_string(name)}
  end

  @spec reserved(keyword()) :: [String.t()]
  def reserved(opts),
    do: (Keyword.get(opts, :except, []) ++ @reserved) -- Keyword.get(opts, :allow_reserved, [])

  @spec enforced([property()]) :: [atom()]
  def enforced(properties) do
    for {name, :required, type, _key} <- properties, default(type) == nil, do: name
  end

  @spec fields([property()]) :: keyword()
  def fields(properties) do
    for({name, presence, type, _key} <- properties, do: {name, field_default(presence, type)}) ++
      [custom: %{}]
  end

  @spec typespec([property()]) :: Macro.t()
  def typespec(properties) do
    fields =
      for {name, presence, type, _key} <- properties do
        case presence do
          :required -> {name, Property.typespec(type)}
          :optional -> {name, quote(do: unquote(Property.typespec(type)) | nil)}
        end
      end

    custom = quote(do: %{String.t() => term()})
    quote(do: %__MODULE__{unquote_splicing(fields ++ [custom: custom])})
  end

  # An optional constant that is absent stays absent.
  defp field_default(:required, type), do: default(type)
  defp field_default(:optional, _type), do: nil

  defp default({:const, value}), do: value
  defp default(_type), do: nil
end
