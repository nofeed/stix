defmodule Stix.V21.Bundle do
  @moduledoc """
  A container for any set of STIX Objects (section 8).

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> {:ok, bundle} = Stix.V21.Bundle.new(objects: [identity])
      iex> bundle.objects == [identity]
      true
  """

  alias Stix.Error
  alias Stix.V21.Schema

  use Schema,
    required: [type: {:const, "bundle"}, id: {:identifier, {:only, ["bundle"]}}],
    optional: [objects: {:list, {:struct, Stix.V21}}]

  @doc """
  Builds and validates a bundle. `id` is generated unless given.

  `objects` are structs, or maps with string keys as in JSON. They may be of any
  type, and keep the property names that STIX reserves, so that objects from
  others can be republished.
  """
  def new(attributes),
    do: Schema.new(__MODULE__, Map.new(attributes), %{id: Stix.Identifier.generate("bundle")})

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
  @spec decode(term(), mode: :strict | :partial) ::
          {:ok, t()} | {:ok, t(), [{non_neg_integer(), Error.t()}]} | {:error, Error.t()}
  def decode(value, opts) do
    case mode!(opts) do
      :strict -> decode(value)
      :partial -> decode_partial(value)
    end
  end

  @doc false
  @spec mode!(keyword()) :: :strict | :partial
  def mode!(opts) when not is_list(opts),
    do: raise(ArgumentError, "expected the options to be a keyword list, got: #{inspect(opts)}")

  def mode!(opts) do
    mode = opts |> Keyword.validate!(mode: :strict) |> Keyword.fetch!(:mode)

    if mode in [:strict, :partial],
      do: mode,
      else:
        raise(ArgumentError, "expected :mode to be :strict or :partial, got: #{inspect(mode)}")
  end

  defp decode_partial(%__MODULE__{} = bundle) do
    with {:ok, map} <- Schema.checked_map(bundle), do: decode_partial(map)
  end

  # `length/1` fails the guard for what is not a proper list.
  defp decode_partial(%{"objects" => [_ | _] = objects} = map)
       when is_integer(length(objects)) do
    with {:ok, bundle} <- map |> Map.delete("objects") |> decode() do
      # Without the bundle's custom properties, which are already checked.
      alone = %{"type" => "bundle", "id" => bundle.id}
      results = Enum.map(objects, &decode(Map.put(alone, "objects", [&1])))
      valid = for {:ok, %{objects: [object]}} <- results, do: object

      invalid =
        for {{:error, %{path: ["objects", 0 | path]} = error}, index} <- Enum.with_index(results),
            do: {index, %{error | path: ["objects", index | path]}}

      {:ok, %{bundle | objects: if(valid != [], do: valid)}, invalid}
    end
  end

  defp decode_partial(value),
    do: with({:ok, bundle} <- decode(value), do: {:ok, bundle, []})

  @impl true
  def validate(%__MODULE__{objects: objects}) do
    case Enum.find_index(objects || [], &is_struct(&1, __MODULE__)) do
      nil -> :ok
      index -> Error.new(:not_a_stix_object, ["objects", index])
    end
  end
end
