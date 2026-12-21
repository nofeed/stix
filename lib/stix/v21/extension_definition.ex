defmodule Stix.V21.ExtensionDefinition do
  @moduledoc """
  The definition of an extension (section 7.3).

      iex> definition =
      ...>   Stix.V21.ExtensionDefinition.new!(
      ...>     created_by_ref: "identity--11b76a96-5d2b-45e0-8a5a-f6994f370731",
      ...>     name: "Extension Foo 1a",
      ...>     schema: "https://www.example.com/schema-foo-1a/v1/",
      ...>     version: "1.2.1",
      ...>     extension_types: ["toplevel-property-extension"],
      ...>     extension_properties: ["toxicity", "rank"]
      ...>   )
      iex> definition.extension_types
      ["toplevel-property-extension"]

  `schema` is kept as text: it is never fetched.
  """

  alias Stix.Error

  @extension_types ~w(new-sdo new-sco new-sro property-extension toplevel-property-extension)

  use Stix.V21.Object,
    type: "extension-definition",
    except: ~w(confidence lang extensions),
    required: [
      created_by_ref: {:identifier, {:only, ["identity"]}},
      name: :string,
      schema: :string,
      version: :string,
      extension_types: {:list, {:one_of, @extension_types}}
    ],
    optional: [
      description: :string,
      extension_properties: {:list, :property_name}
    ]

  @doc false
  # The values of `extension_types`, and of `extension_type` in an extension.
  @spec extension_types() :: [String.t(), ...]
  def extension_types, do: @extension_types

  @impl true
  def validate(%__MODULE__{extension_properties: [_ | _], extension_types: types}) do
    if "toplevel-property-extension" in types,
      do: :ok,
      else:
        Error.new(
          {:only_with, "extension_types", "toplevel-property-extension"},
          ["extension_properties"]
        )
  end

  def validate(%__MODULE__{}), do: :ok
end
