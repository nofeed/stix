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

  @doc "Builds and validates a bundle. `id` is generated unless given."
  @impl true
  def new(attributes) do
    generated = %{id: Stix.Identifier.generate("bundle")}
    Schema.new(__MODULE__, Map.merge(generated, Map.new(attributes)))
  end

  @impl true
  def validate(%__MODULE__{objects: objects}) do
    case Enum.find_index(objects || [], &is_struct(&1, __MODULE__)) do
      nil -> :ok
      index -> Stix.Error.new(:not_a_stix_object, ["objects", index])
    end
  end
end
