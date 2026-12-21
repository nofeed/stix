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

  alias Stix.{Error, Timestamp}
  alias Stix.V21.{MarkingDefinition, ObjectTypes}

  use Stix.V21.Object,
    type: "extension-definition",
    except: ~w(confidence lang extensions),
    required: [
      created_by_ref: {:identifier, {:only, ["identity"]}},
      name: :string,
      schema: :string,
      version: :string,
      extension_types: {:list, {:one_of, ObjectTypes.extension_types()}}
    ],
    optional: [
      description: :string,
      extension_properties: {:list, :property_name}
    ]

  @doc false
  # The definitions among `objects`, and those given, by id. Given ones win, and
  # then the latest version (section 3.6). The published TLP 2.0 extension is
  # always known, and wins over any other.
  @spec definitions([term()], [t()]) :: %{String.t() => t()}
  def definitions(objects, given) do
    published = [MarkingDefinition.tlp_extension_definition()]

    for definition <- by_version(objects) ++ by_version(given) ++ published,
        into: %{},
        do: {definition.id, definition}
  end

  defp by_version(objects),
    do:
      objects |> Enum.filter(&is_struct(&1, __MODULE__)) |> Enum.sort_by(& &1.modified, Timestamp)

  @doc false
  # The keys of an object's extensions that have a definition, and their values.
  @spec defined_extensions(struct()) :: %{String.t() => term()}
  def defined_extensions(object) do
    extensions =
      case object do
        %Stix.V21.Unsupported{custom: custom} -> Map.get(custom, "extensions")
        %{extensions: extensions} -> extensions
        _object -> nil
      end

    if is_map(extensions),
      do:
        Map.filter(extensions, fn {key, _} ->
          String.starts_with?(key, "extension-definition--")
        end),
      else: %{}
  end

  @doc false
  # The `extension_type` of each extension must be one of its definition's.
  @spec check_usage(struct(), %{String.t() => t()}) :: :ok | {:error, Error.t()}
  def check_usage(object, definitions) do
    invalid =
      for {key, %{"extension_type" => type}} <- Enum.sort(defined_extensions(object)),
          %__MODULE__{extension_types: types} <- [definitions[key]],
          type not in types,
          do: Error.new({:expected, {:one_of, types}}, ["extensions", key, "extension_type"])

    List.first(invalid, :ok)
  end

  @impl true
  def validate(%__MODULE__{} = definition) do
    with :ok <- check_published(definition, MarkingDefinition.tlp_extension_definition()),
         do: check_extension_properties(definition)
  end

  # The published TLP 2.0 extension cannot be redefined, as TLP markings cannot.
  defp check_published(%{id: id} = definition, %{id: id} = published),
    do: MarkingDefinition.check_published(definition, published, [])

  defp check_published(_definition, _published), do: :ok

  defp check_extension_properties(%{extension_properties: [_ | _], extension_types: types}) do
    if "toplevel-property-extension" in types,
      do: :ok,
      else:
        Error.new(
          {:only_with, "extension_types", "toplevel-property-extension"},
          ["extension_properties"]
        )
  end

  defp check_extension_properties(_definition), do: :ok
end
