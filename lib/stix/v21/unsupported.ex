defmodule Stix.V21.Unsupported do
  @moduledoc """
  An object whose type this version does not model, including custom types.

  Only `type`, `id` and `granular_markings` are checked. Every other property is kept unchanged in
  `custom`, so bundles that contain such objects are read and written without loss.

  Later versions will model more types. Those objects then get their own struct
  instead of this one.

      iex> json = ~s({"type":"note","id":"note--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f","content":"Hi"})
      iex> {:ok, object} = Stix.decode(json)
      iex> {object.__struct__, object.type, object.custom}
      {Stix.V21.Unsupported, "note", %{"content" => "Hi"}}
  """

  # `defanged` is a property of the cyber-observables that are not modelled yet.
  use Stix.V21.Schema,
    required: [type: :string, id: {:identifier, {:except, []}}],
    allow_reserved: ["defanged"]

  alias Stix.{Error, Identifier}
  alias Stix.V21
  alias Stix.V21.{GranularMarking, Property, Schema}

  @doc """
  Builds and validates an object of a type without a module of its own.

  Attribute names are atoms: `type`, `id` and `custom`, a map with string keys.
  The type cannot be `action`, which STIX reserves.
  """
  def new(attributes) do
    with {:ok, object} <- Schema.new(__MODULE__, Map.new(attributes)) do
      if object.type == "action", do: Error.new(:reserved, ["type"]), else: {:ok, object}
    end
  end

  @impl true
  def decode(%_{} = struct) do
    with {:ok, map} <- Schema.checked_map(struct), do: decode(map)
  end

  def decode(value) do
    with {:ok, object} <- from_map(value) do
      if V21.modelled?(object.type),
        do: Error.new({:expected, :unsupported_type}, ["type"]),
        else: {:ok, object}
    end
  end

  @doc false
  @spec from_map(term()) :: {:ok, t()} | {:error, Error.t()}
  def from_map(%{} = map) do
    {known, custom} = Map.split(map, ["type", "id"])

    with :ok <- Schema.check_string_keys(map),
         {:ok, object} <- Schema.decode(__MODULE__, known),
         object = %{object | custom: custom},
         :ok <- check_granular_markings(object),
         do: {:ok, object}
  end

  def from_map(value), do: Schema.decode(__MODULE__, value)

  defp check_granular_markings(%{custom: %{"granular_markings" => markings}} = object) do
    type = {:list, {:struct, GranularMarking}}

    with {:ok, [markings]} <-
           Property.collect([{"granular_markings", markings}], &Property.cast(type, &1)),
         do: GranularMarking.check_selectors(object, markings)
  end

  defp check_granular_markings(_object), do: :ok

  @impl true
  def validate(%__MODULE__{type: type, id: id}) do
    if Identifier.type(id) == {:ok, type},
      do: :ok,
      else: Error.new({:expected, {:identifier, {:only, [type]}}}, ["id"])
  end
end
