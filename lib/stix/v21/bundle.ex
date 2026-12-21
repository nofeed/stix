defmodule Stix.V21.Bundle do
  @moduledoc """
  A container for any set of STIX Objects (section 8).

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> {:ok, bundle} = Stix.V21.Bundle.new(objects: [identity])
      iex> bundle.objects == [identity]
      true
  """

  alias Stix.Error
  alias Stix.V21.{ExtensionDefinition, Property, Schema}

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
  def new(attributes) do
    generated = %{id: Stix.Identifier.generate("bundle")}

    with {:ok, bundle} <- Schema.new(__MODULE__, Map.new(attributes), generated),
         do: check_extensions(bundle, [])
  end

  @doc """
  Validates decoded JSON (a map with string keys) into a bundle.

  Also takes a bundle, to validate it again after updating it directly. The
  extensions of the objects are checked against the extension definitions among
  them; see `decode/2` for others.
  """
  @impl true
  def decode(value), do: decode_checked(value, [])

  defp decode_checked(value, given) do
    with {:ok, bundle} <- Schema.decode(__MODULE__, value), do: check_extensions(bundle, given)
  end

  @doc """
  Decodes a bundle, with the option `:mode`.

    * `:strict`, the default, is the same as `decode/1`.

    * `:partial` leaves out the invalid objects. It returns each of those with
      its index in `objects` and the error that `decode/1` would give for it. If
      none is valid, `objects` is `nil`. A bundle that is invalid for another
      reason is still an error.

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
    opts = options!(opts, mode: :strict, extension_definitions: [])
    given = opts[:extension_definitions]

    case opts[:mode] do
      :strict -> decode_checked(value, given)
      :partial -> decode_partial(value, given)
    end
  end

  @doc false
  # Checks options against the allowed ones and their defaults.
  @spec options!(keyword(), keyword()) :: keyword()
  def options!(opts, _defaults) when not is_list(opts),
    do: raise(ArgumentError, "expected the options to be a keyword list, got: #{inspect(opts)}")

  def options!(opts, defaults) do
    opts = Keyword.validate!(opts, defaults)
    Enum.each(opts, &check_option/1)
    opts
  end

  defp check_option({:mode, mode}) when mode in [:strict, :partial], do: :ok

  defp check_option({:mode, mode}),
    do: raise(ArgumentError, "expected :mode to be :strict or :partial, got: #{inspect(mode)}")

  defp check_option({:extension_definitions, given}) do
    unless is_list(given) and Enum.all?(given, &is_struct(&1, ExtensionDefinition)) do
      raise ArgumentError,
            "expected :extension_definitions to be a list of Stix.V21.ExtensionDefinition, " <>
              "got: #{inspect(given)}"
    end
  end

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

    case Property.collect(indexed, &check_usage(&1, definitions)) do
      {:ok, _objects} -> {:ok, bundle}
      {:error, error} -> Error.at(error, "objects")
    end
  end

  defp check_usage(object, definitions) do
    with :ok <- ExtensionDefinition.check_usage(object, definitions), do: {:ok, object}
  end

  defp decode_partial(%__MODULE__{} = bundle, given) do
    with {:ok, map} <- Schema.checked_map(bundle), do: decode_partial(map, given)
  end

  # `length/1` fails the guard for what is not a proper list.
  defp decode_partial(%{"objects" => [_ | _] = objects} = map, given)
       when is_integer(length(objects)) do
    with {:ok, bundle} <- map |> Map.delete("objects") |> decode() do
      # Without the bundle's custom properties, which are already checked.
      alone = %{"type" => "bundle", "id" => bundle.id}
      results = Enum.map(objects, &Schema.decode(__MODULE__, Map.put(alone, "objects", [&1])))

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

  defp decode_partial(value, given),
    do: with({:ok, bundle} <- decode_checked(value, given), do: {:ok, bundle, []})

  @impl true
  def validate(%__MODULE__{objects: objects}) do
    case Enum.find_index(objects || [], &is_struct(&1, __MODULE__)) do
      nil -> :ok
      index -> Error.new(:not_a_stix_object, ["objects", index])
    end
  end
end
