defmodule Stix.V21.Bundle do
  @moduledoc """
  A container for any set of STIX Objects (section 8).

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> {:ok, bundle} = Stix.V21.Bundle.new(objects: [identity])
      iex> bundle.objects == [identity]
      true
  """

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

  @impl true
  def validate(%__MODULE__{objects: objects}) do
    case Enum.find_index(objects || [], &is_struct(&1, __MODULE__)) do
      nil -> :ok
      index -> Stix.Error.new(:not_a_stix_object, ["objects", index])
    end
  end
end
