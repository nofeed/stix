defmodule Stix.V21.Bundle do
  @moduledoc """
  A container for any set of STIX Objects (section 8).

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> {:ok, bundle} = Stix.V21.Bundle.new(objects: [identity])
      iex> bundle.objects == [identity]
      true
  """

  alias Stix.Error
  alias Stix.V21
  alias Stix.V21.{CustomObject, ExtensionDefinition, Property, Schema}

  use Schema,
    required: [type: {:const, "bundle"}, id: {:identifier, {:only, ["bundle"]}}],
    optional: [objects: {:list, {:struct, Stix.V21}}]

  @doc """
  Builds and validates a bundle. `id` is generated unless given.

  `objects` are structs, or maps with string keys as in JSON. They may be of any
  type, and keep the property names that STIX reserves, so that objects from
  others can be republished.

  The extensions of the objects are checked against the extension definitions
  among them, as when decoding.
  """
  def new(attributes),
    do: Schema.new(__MODULE__, Map.new(attributes), %{id: Stix.Identifier.generate("bundle")})

  @doc """
  Validates decoded JSON (a map with string keys) into a bundle.

  Also takes a bundle, to validate it again after updating it directly. The
  extensions of the objects are checked against the extension definitions among
  them; see `decode/2` for others.
  """
  @impl true
  def decode(value), do: decode(value, [])

  defp decode_checked(value, given, by_type) do
    with {:ok, bundle} <- decode_bundle(value, by_type), do: check_extensions(bundle, given)
  end

  # The objects are decoded apart from the rest, because the schema of `objects`
  # only knows the types that STIX defines.
  defp decode_bundle(%__MODULE__{} = bundle, by_type) do
    with {:ok, map} <- Schema.checked_map(bundle), do: decode_bundle(map, by_type)
  end

  defp decode_bundle(%{"objects" => objects} = map, by_type) do
    decode_object = &CustomObject.decode_custom(&1, by_type, fn o -> V21.decode_object(o) end)

    with {:ok, bundle} <- Schema.decode(__MODULE__, Map.delete(map, "objects")),
         {:ok, objects} <- objects |> Property.list(decode_object) |> at_objects(),
         bundle = %{bundle | objects: objects},
         :ok <- validate(bundle),
         do: {:ok, bundle}
  end

  defp decode_bundle(value, _by_type), do: Schema.decode(__MODULE__, value)

  defp at_objects({:error, error}), do: Error.at(error, "objects")
  defp at_objects(result), do: result

  @doc """
  Decodes a bundle, with these options.

    * `:mode`: `:strict`, the default, returns the first error. `:partial`
      leaves out the invalid objects. It returns each of those with its index in
      `objects` and its error. If none is valid, `objects` is `nil`. A bundle
      that is invalid for another reason is still an error.

    * `:extension_definitions`, a list of `Stix.V21.ExtensionDefinition`. The
      extensions of the objects whose definition is known must have an
      `extension_type` that it lists. The definitions among the objects of the
      bundle are known too, and those given win over them. The published TLP 2.0
      extension is always known and cannot be replaced. Nothing is fetched.

    * `:types`, a list of modules of custom types; see `Stix.V21.CustomObject`.
      The default is the list in the application environment.

  Options that are not a keyword list, and any other option or mode, raise
  `ArgumentError`.

  Like `decode/1`, it takes JSON that is already decoded. `Stix.decode/2` takes
  text, and also reports repeated keys.

      iex> json = %{
      ...>   "type" => "bundle",
      ...>   "id" => "bundle--5d0092c5-5f74-4287-9642-33f4c354e56d",
      ...>   "objects" => [
      ...>     %{"type" => "identity"},
      ...>     %{"type" => "note", "id" => "note--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"}
      ...>   ]
      ...> }
      iex> {:ok, bundle, [{0, error}]} = Stix.V21.Bundle.decode(json, mode: :partial)
      iex> Enum.map(bundle.objects, & &1.type)
      ["note"]
      iex> Exception.message(error)
      "objects[0].spec_version: is required"
  """
  @spec decode(term(), mode: :strict | :partial, extension_definitions: [ExtensionDefinition.t()]) ::
          {:ok, t()} | {:ok, t(), [{non_neg_integer(), Error.t()}]} | {:error, Error.t()}
  def decode(value, opts) do
    opts = options!(opts, decode_options())
    {given, by_type} = {opts[:extension_definitions], opts[:types]}

    case opts[:mode] do
      :strict -> decode_checked(value, given, by_type)
      :partial -> decode_partial(value, given, by_type)
    end
  end

  @doc false
  # Checks options against the allowed ones and their defaults.
  @spec options!(keyword(), keyword()) :: keyword()
  def options!(opts, _defaults) when not is_list(opts),
    do: raise(ArgumentError, "expected the options to be a keyword list, got: #{inspect(opts)}")

  def options!(opts, defaults), do: opts |> Keyword.validate!(defaults) |> Enum.map(&option!/1)

  @doc false
  # The options of decoding, with their defaults.
  @spec decode_options() :: keyword()
  def decode_options do
    [
      mode: :strict,
      extension_definitions: [],
      types: Application.get_env(:stix, :custom_types, [])
    ]
  end

  defp option!({:mode, mode} = option) when mode in [:strict, :partial], do: option

  defp option!({:mode, mode}),
    do: raise(ArgumentError, "expected :mode to be :strict or :partial, got: #{inspect(mode)}")

  defp option!({:extension_definitions, given} = option) do
    if is_list(given) and Enum.all?(given, &is_struct(&1, ExtensionDefinition)),
      do: option,
      else:
        raise(
          ArgumentError,
          "expected :extension_definitions to be a list of Stix.V21.ExtensionDefinition, " <>
            "got: #{inspect(given)}"
        )
  end

  # Custom types become a map from each type to its module.
  defp option!({:types, modules}), do: {:types, CustomObject.by_type!(modules)}

  @doc false
  # The extension definitions that apply to a decoded value: those of a bundle's
  # objects, and those given, which win.
  @spec definitions(term(), [ExtensionDefinition.t()]) :: %{String.t() => ExtensionDefinition.t()}
  def definitions(%__MODULE__{objects: objects}, given),
    do: ExtensionDefinition.definitions(objects || [], given)

  def definitions(_value, given), do: ExtensionDefinition.definitions([], given)

  @doc false
  # Checks how a decoded value uses the extensions with a known definition.
  @spec check_extensions(value, [ExtensionDefinition.t()]) :: {:ok, value} | {:error, Error.t()}
        when value: term()
  def check_extensions(value, given), do: check_usage(value, definitions(value, given))

  defp check_usage(%__MODULE__{objects: objects} = bundle, definitions) do
    indexed = Enum.with_index(objects || [], &{&2, &1})

    with {:ok, _objects} <-
           indexed |> Property.collect(&check_usage(&1, definitions)) |> at_objects(),
         do: {:ok, bundle}
  end

  defp check_usage(object, definitions) do
    with :ok <- ExtensionDefinition.check_usage(object, definitions), do: {:ok, object}
  end

  defp decode_partial(%__MODULE__{} = bundle, given, by_type) do
    with {:ok, map} <- Schema.checked_map(bundle), do: decode_partial(map, given, by_type)
  end

  # `length/1` fails the guard for what is not a proper list.
  defp decode_partial(%{"objects" => [_ | _] = objects} = map, given, by_type)
       when is_integer(length(objects)) do
    with {:ok, bundle} <- map |> Map.delete("objects") |> decode() do
      # Without the bundle's custom properties, which are already checked.
      alone = %{"type" => "bundle", "id" => bundle.id}

      results = Enum.map(objects, &decode_bundle(Map.put(alone, "objects", [&1]), by_type))

      # The definitions among the valid objects apply to all of them.
      decoded = for {:ok, %{objects: [object]}} <- results, do: object
      definitions = ExtensionDefinition.definitions(decoded, given)

      results =
        Enum.map(results, &with({:ok, one} <- &1, do: check_usage(one, definitions)))

      valid = for {:ok, %{objects: [object]}} <- results, do: object

      invalid =
        for {{:error, %{path: ["objects", 0 | path]} = error}, index} <- Enum.with_index(results),
            do: {index, %{error | path: ["objects", index | path]}}

      {:ok, %{bundle | objects: if(valid != [], do: valid)}, invalid}
    end
  end

  defp decode_partial(value, given, by_type),
    do: with({:ok, bundle} <- decode_checked(value, given, by_type), do: {:ok, bundle, []})

  @impl true
  def validate(%__MODULE__{objects: objects}) do
    case Enum.find_index(objects || [], &is_struct(&1, __MODULE__)) do
      nil -> :ok
      index -> Error.new(:not_a_stix_object, ["objects", index])
    end
  end
end
