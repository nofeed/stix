defmodule Stix.V21.Unsupported do
  @moduledoc """
  An object whose type this version does not model, including custom types.

  Only `type` and `id` are checked. Every other property is kept unchanged in
  `custom`, so bundles that contain such objects are read and written without loss.

      iex> json = ~s({"type":"tool","id":"tool--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f","name":"VNC"})
      iex> {:ok, object} = Stix.decode(json)
      iex> {object.__struct__, object.type, object.custom}
      {Stix.V21.Unsupported, "tool", %{"name" => "VNC"}}
  """

  use Stix.V21.Schema, required: [type: :string, id: {:identifier, {:except, []}}]

  alias Stix.{Error, Identifier}
  alias Stix.V21.Schema

  @impl true
  def decode(%_{} = struct) do
    with {:ok, map} <- Schema.checked_map(struct), do: decode(map)
  end

  def decode(%{} = map) do
    {known, custom} = Map.split(map, ["type", "id"])

    with {:ok, object} <- Schema.decode(__MODULE__, known),
         object = %{object | custom: custom},
         {:ok, _map} <- Schema.checked_map(object),
         do: {:ok, object}
  end

  def decode(value), do: Schema.decode(__MODULE__, value)

  @impl true
  def validate(%__MODULE__{type: type, id: id}) do
    if Identifier.type(id) == {:ok, type},
      do: :ok,
      else: Error.new({:expected, {:identifier, {:only, [type]}}}, ["id"])
  end
end
