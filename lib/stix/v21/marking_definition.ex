defmodule Stix.V21.MarkingDefinition do
  @moduledoc """
  A restriction on how marked content can be used or shared (section 7.2.1).

  Objects refer to it in `object_marking_refs` and `granular_markings`:

      iex> alias Stix.V21.{Identity, MarkingDefinition}
      iex> marking = MarkingDefinition.tlp("2.0", "amber+strict")
      iex> Identity.new!(name: "ACME", object_marking_refs: [marking.id]).object_marking_refs
      ["marking-definition--939a9414-2ddd-4d32-a0cd-375ea402b003"]

  Statements can be made freely, but the only TLP markings are the published
  ones that `tlp/2` returns:

      iex> statement = %{"statement" => "Copyright 2019, Example Corp"}
      iex> {:ok, marking} =
      ...>   Stix.V21.MarkingDefinition.new(definition_type: "statement", definition: statement)
      iex> marking.definition
      %{"statement" => "Copyright 2019, Example Corp"}

  Marking definitions have no versions.
  """

  alias Stix.{Error, Identifier, Timestamp}
  alias Stix.V21.{GranularMarking, Object, Property, Schema}

  use Schema,
      Object.properties(
        type: "marking-definition",
        optional: [
          name: :string,
          definition_type: {:open_vocab, "definition_type"},
          definition: :object
        ],
        # Section 7.2.1.1.
        except: ~w(modified revoked labels confidence lang)
      )

  # TLP 1.0: section 7.2.1.4. TLP 2.0: the marking-definition objects of
  # https://github.com/oasis-open/cti-stix-common-objects, commit
  # 248eaa31b9ffdf114fde8039518facdc384636ef.
  @tlp %{
    {"1.0", "white"} => "marking-definition--613f2e26-407d-48c7-9eca-b8e91df99dc9",
    {"1.0", "green"} => "marking-definition--34098fce-860f-48ae-8e50-ebd3cc5e41da",
    {"1.0", "amber"} => "marking-definition--f88d31f6-486f-44da-b317-01333bde0b82",
    {"1.0", "red"} => "marking-definition--5e57c739-391a-4eb3-b6be-7d15ca92d5ed",
    {"2.0", "clear"} => "marking-definition--94868c89-83c2-464b-929b-a1a8aa3c8487",
    {"2.0", "green"} => "marking-definition--bab4a63c-aed9-4cf5-a766-dfca5abac2bb",
    {"2.0", "amber"} => "marking-definition--55d920b0-5e8b-4f79-9ee9-91f868d9b421",
    {"2.0", "amber+strict"} => "marking-definition--939a9414-2ddd-4d32-a0cd-375ea402b003",
    {"2.0", "red"} => "marking-definition--e828b379-4e03-4974-9ac4-e53a884c97c1"
  }
  @tlp_by_id Map.new(@tlp, fn {tlp, id} -> {id, tlp} end)
  @tlp_order ~w(clear green amber amber+strict red)
  @tlp_2_extension "extension-definition--60a3c5c5-0d10-413e-aab3-9e08dde9e88d"

  @doc """
  Returns the TLP version and level of a published TLP marking id, or `nil` for
  any other value. Ids are compared exactly, so an upper-case copy is not one.

  It reads the id only, and does not check a marking object. Decoding a marking
  definition checks that its content is that of the published one.

      iex> Stix.V21.MarkingDefinition.tlp_level(
      ...>   "marking-definition--939a9414-2ddd-4d32-a0cd-375ea402b003"
      ...> )
      {"2.0", "amber+strict"}
      iex> Stix.V21.MarkingDefinition.tlp_level("marking-definition--4a0042fe-8b88-40fe-9600-dfa128ce6fbd")
      nil
  """
  @spec tlp_level(term()) :: {String.t(), String.t()} | nil
  def tlp_level(id), do: Map.get(@tlp_by_id, id)

  @doc """
  Returns the strictest TLP level among marking-definition ids, or `nil` when
  none is a published TLP marking.

  The levels are those of TLP 2.0, from the least strict: `"clear"`, `"green"`,
  `"amber"`, `"amber+strict"` and `"red"`. TLP 1.0 `white` is given as
  `"clear"`, and its other levels as the TLP 2.0 level of the same name.

      iex> Stix.V21.MarkingDefinition.strictest_tlp([
      ...>   "marking-definition--613f2e26-407d-48c7-9eca-b8e91df99dc9",
      ...>   "marking-definition--939a9414-2ddd-4d32-a0cd-375ea402b003",
      ...>   "marking-definition--f88d31f6-486f-44da-b317-01333bde0b82"
      ...> ])
      "amber+strict"

      iex> Stix.V21.MarkingDefinition.strictest_tlp(["marking-definition--613f2e26-407d-48c7-9eca-b8e91df99dc9"])
      "clear"

      iex> Stix.V21.MarkingDefinition.strictest_tlp(["marking-definition--4a0042fe-8b88-40fe-9600-dfa128ce6fbd"])
      nil
  """
  @spec strictest_tlp([term()]) :: String.t() | nil
  def strictest_tlp(refs) when is_list(refs) do
    refs
    |> Enum.flat_map(fn ref ->
      case tlp_level(ref) do
        {_version, "white"} -> ["clear"]
        {_version, level} -> [level]
        nil -> []
      end
    end)
    |> Enum.max_by(&Enum.find_index(@tlp_order, fn level -> level == &1 end), fn -> nil end)
  end

  @doc """
  Returns a published Traffic Light Protocol marking. Raises if there is none.

  TLP `"1.0"` has the levels `white`, `green`, `amber` and `red`. TLP `"2.0"` has
  `clear`, `green`, `amber`, `amber+strict` and `red`.

      iex> Stix.V21.MarkingDefinition.tlp("2.0", "clear").name
      "TLP:CLEAR"
  """
  @spec tlp(String.t(), String.t()) :: t()
  def tlp("1.0", level) do
    %__MODULE__{
      id: Map.fetch!(@tlp, {"1.0", level}),
      created: %Timestamp{seconds: "2017-01-20T00:00:00", fraction: "000"},
      name: tlp_name(level),
      definition_type: "tlp",
      definition: %{"tlp" => level}
    }
  end

  def tlp("2.0", level) do
    %__MODULE__{
      id: Map.fetch!(@tlp, {"2.0", level}),
      created: %Timestamp{seconds: "2022-10-01T00:00:00", fraction: "000"},
      name: tlp_name(level),
      extensions: %{
        @tlp_2_extension => %{"extension_type" => "property-extension", "tlp_2_0" => level}
      }
    }
  end

  @doc false
  # The published definition of the TLP 2.0 extension, from the same commit.
  @spec tlp_extension_definition() :: Stix.V21.ExtensionDefinition.t()
  def tlp_extension_definition do
    %Stix.V21.ExtensionDefinition{
      id: @tlp_2_extension,
      created: %Timestamp{seconds: "2022-10-01T00:00:00", fraction: "000"},
      modified: %Timestamp{seconds: "2022-10-01T00:00:00", fraction: "000"},
      created_by_ref: "identity--b3bca3c2-1f3d-4b54-b44f-dac42c3a8f01",
      name: "TLP 2.0",
      description: "This defines TLP 2.0 as a STIX extension",
      schema:
        "https://github.com/oasis-open/cti-stix-common-objects/tree/master/extension-definition-specifications/tlp-2.0",
      version: "1.0.0",
      extension_types: ["property-extension"]
    }
  end

  @doc """
  Builds and validates a marking. `id` and `created` are generated unless given.

  It needs either a `definition_type` with a `definition`, which is a map with
  string keys, or `extensions`.
  """
  def new(attributes) do
    generated = %{id: Identifier.generate("marking-definition"), created: Timestamp.now()}

    with {:ok, marking} <- Schema.new(__MODULE__, Map.new(attributes), generated),
         :ok <- Schema.check_milliseconds(marking, [:created]),
         :ok <- check_name(marking, missing_name(marking)),
         do: {:ok, marking}
  end

  defp check_name(_marking, nil), do: :ok
  defp check_name(_marking, name), do: Error.new({:expected, {:const, name}}, ["name"])

  @impl true
  def deviations(%__MODULE__{} = marking) do
    name = missing_name(marking)
    if name, do: [{["name"], name}], else: []
  end

  # The published name, if this is a TLP 1.0 marking without it. Such markings
  # come from STIX 2.0, where they had no name.
  defp missing_name(%{name: nil} = marking) do
    case claimed_tlp(marking) do
      {{"1.0", level} = tlp, _path} when is_map_key(@tlp, tlp) -> tlp_name(level)
      _other -> nil
    end
  end

  defp missing_name(_marking), do: nil

  @impl true
  def validate(%__MODULE__{} = marking) do
    with :ok <- check_definition(marking),
         :ok <- check_tlp(marking, claimed_tlp(marking)),
         :ok <- check_own_references(marking),
         do: GranularMarking.check_selectors(marking, marking.granular_markings)
  end

  defp check_definition(%{definition_type: nil, extensions: nil}),
    do: Error.new(:required, ["definition_type"])

  defp check_definition(%{definition: nil, extensions: nil}),
    do: Error.new(:required, ["definition"])

  defp check_definition(%{definition_type: "statement", definition: %{"statement" => text}}) do
    case Property.cast(:string, text) do
      {:ok, _text} -> :ok
      {:error, error} -> Error.new(error.reason, ["definition", "statement"])
    end
  end

  defp check_definition(%{definition_type: "statement", definition: %{}}),
    do: Error.new(:required, ["definition", "statement"])

  defp check_definition(_marking), do: :ok

  # The TLP marking that this one says it is, by its level or else by its id.
  defp claimed_tlp(%{definition_type: type, definition: definition})
       when type == "tlp" or (type == nil and is_map_key(definition, "tlp")),
       do: {{"1.0", definition["tlp"]}, ["definition", "tlp"]}

  defp claimed_tlp(%{extensions: %{@tlp_2_extension => extension}}) do
    level =
      case extension do
        %{"tlp_2_0" => level} -> level
        _ -> nil
      end

    {{"2.0", level}, ["extensions", @tlp_2_extension, "tlp_2_0"]}
  end

  defp claimed_tlp(%{id: id}), do: {tlp_level(id), ["id"]}

  defp check_tlp(_marking, {nil, _path}), do: :ok

  defp check_tlp(marking, {{version, level}, _path}) when is_map_key(@tlp, {version, level}) do
    ignored = if missing_name(marking), do: [:name], else: []
    check_published(marking, tlp(version, level), ignored)
  end

  defp check_tlp(_marking, {{version, _level}, path}) do
    levels = for {{^version, level}, _id} <- @tlp, do: level
    Error.new({:expected, {:one_of, levels}}, path)
  end

  @doc false
  # Fails where an object differs from the published one, except in its custom
  # properties, which are kept as on any object, and in those `ignored`.
  @spec check_published(struct(), struct(), [atom()]) :: :ok | {:error, Error.t()}
  def check_published(object, published, ignored) do
    expected = published |> Map.from_struct() |> Map.drop([:custom | ignored])

    case Enum.find(expected, fn {name, value} -> not matches?(Map.fetch!(object, name), value) end) do
      nil -> :ok
      {name, nil} -> Error.new(:not_in_published_tlp, [Atom.to_string(name)])
      {name, value} -> Error.new({:expected, {:const, value}}, [Atom.to_string(name)])
    end
  end

  defp matches?(%Timestamp{} = a, %Timestamp{} = b), do: Timestamp.compare(a, b) == :eq
  defp matches?(value, expected), do: value == expected

  defp check_own_references(%{id: id} = marking) do
    granular = for %{marking_ref: ref} <- marking.granular_markings || [], do: ref

    cond do
      index = Enum.find_index(marking.object_marking_refs || [], &(&1 == id)) ->
        Error.new(:circular, ["object_marking_refs", index])

      index = Enum.find_index(granular, &(&1 == id)) ->
        Error.new(:circular, ["granular_markings", index, "marking_ref"])

      true ->
        :ok
    end
  end

  defp tlp_name(level), do: "TLP:" <> String.upcase(level)
end
