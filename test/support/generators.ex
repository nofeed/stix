defmodule Stix.Generators do
  @moduledoc false
  # Generates JSON maps for any object module from its property table.

  import ExUnitProperties
  import StreamData

  alias Stix.Timestamp
  alias Stix.V21.ObjectTypes

  # Pairs that must be in chronological order, as {earlier, later}.
  @ordered [
    {"created", "modified"},
    {"first_seen", "last_seen"},
    {"valid_from", "valid_until"},
    {"start_time", "stop_time"}
  ]

  @spec json_object(module()) :: StreamData.t(map())
  def json_object(module) do
    properties = module.__properties__()
    required = for {_, :required, type, key} <- properties, into: %{}, do: {key, value(type)}
    optional = for {_, :optional, type, key} <- properties, into: %{}, do: {key, value(type)}

    gen all required <- fixed_map(required),
            optional <- optional_map(optional),
            custom <- map_of(custom_name(), json_value(), max_length: 3) do
      custom |> Map.merge(optional) |> Map.merge(required) |> put_in_order() |> valid()
    end
  end

  @spec timestamp(Range.t()) :: StreamData.t(String.t())
  def timestamp(digits \\ 0..12) do
    gen all seconds <- integer(0..4_000_000_000),
            fraction <- string(?0..?9, min_length: digits.first, max_length: digits.last) do
      seconds = seconds |> DateTime.from_unix!() |> DateTime.to_iso8601() |> binary_slice(0, 19)
      if fraction == "", do: seconds <> "Z", else: "#{seconds}.#{fraction}Z"
    end
  end

  defp value({:const, value}), do: constant(value)
  defp value({:list, type}), do: list_of(value(type), min_length: 1, max_length: 3)
  defp value({:integer, range}), do: integer(range)
  defp value({:open_vocab, _name}), do: text()

  defp value({:identifier, {:only, types}}),
    do: map(member_of(types), &Stix.Identifier.generate/1)

  defp value({:identifier, {:except, _}}), do: constant(Stix.Identifier.generate("x-acme"))
  defp value(:string), do: text()
  defp value(:boolean), do: boolean()
  defp value(:timestamp), do: timestamp()
  defp value(:millisecond_timestamp), do: timestamp()
  defp value(:language), do: member_of(["en", "de-CH", "zh-Hant-TW"])
  defp value(:relationship_type), do: string([?a..?z, ?0..?9, ?-], min_length: 1)

  defp value(:hex), do: map(binary(min_length: 1), &Base.encode16/1)
  defp value(:hashes), do: map_of(custom_name(), text(), min_length: 1, max_length: 3)

  defp value({:extensions, known}) do
    custom = map(custom_name(), &(String.replace(&1, "_", "-") <> "-ext"))
    defined = map(constant("extension-definition"), &Stix.Identifier.generate/1)
    predefined = for {key, module} <- known, into: %{}, do: {key, extension(module)}

    with_type =
      map(
        tuple({member_of(ObjectTypes.extension_types()), map_of(custom_name(), json_value())}),
        fn {type, properties} -> Map.put(properties, "extension_type", type) end
      )

    gen all others <- map_of(custom, json_value(), min_length: 1, max_length: 2),
            defined <- map_of(defined, with_type, max_length: 2),
            predefined <- optional_map(predefined) do
      others |> Map.merge(defined) |> Map.merge(predefined)
    end
  end

  defp value(:object), do: map_of(text(), json_value(), min_length: 1, max_length: 3)
  defp value({:dictionary, type}), do: map_of(text(), value(type), min_length: 1, max_length: 3)
  defp value({:any, types}), do: one_of(Enum.map(types, &value/1))
  defp value({:one_of, values}), do: member_of(values)
  defp value(:property_name), do: custom_name()
  defp value(:float), do: one_of([float(), integer()])
  defp value(:integer), do: integer()
  defp value(:non_negative_integer), do: non_negative_integer()
  defp value(:second_timestamp), do: timestamp(0..0)

  defp value({:struct, Stix.V21.ExternalReference}) do
    member_of([
      %{"source_name" => "capec", "external_id" => "CAPEC-163"},
      %{"source_name" => "acme", "url" => "https://example.com/a?b=c", "x_acme" => nil},
      %{"source_name" => "acme", "description" => "é", "hashes" => %{"x_foo" => "a"}}
    ])
  end

  defp value({:struct, Stix.V21.GranularMarking}) do
    constant(%{"lang" => "de", "selectors" => ["type", "granular_markings.[0].lang"]})
  end

  defp value({:struct, module}), do: json_object(module)

  # Some extensions need one of their optional properties.
  defp extension(module) do
    optional = for {_, :optional, _type, key} <- module.__properties__(), do: key
    filter(json_object(module), fn json -> Enum.any?(optional, &is_map_key(json, &1)) end)
  end

  defp text, do: string(:utf8, max_length: 20)
  # Without the suffixes that need values of their own kind, such as _ref.
  defp custom_name, do: map(string(?a..?z, min_length: 1, max_length: 10), &"x_#{&1}_v")

  # Nested maps are built from pairs: `tree/2` makes the inner sizes so small
  # that `map_of/3` sometimes cannot find distinct keys and raises.
  @spec json_value() :: StreamData.t(term())
  def json_value do
    tree(one_of([text(), integer(), float(), boolean(), constant(nil)]), fn leaf ->
      pairs = list_of(tuple({text(), leaf}), max_length: 3)
      one_of([list_of(leaf, max_length: 3), map(pairs, &Map.new/1)])
    end

  defp put_in_order(map), do: Enum.reduce(@ordered, map, &put_in_order/2)

  defp put_in_order({earlier, later}, map)
       when is_map_key(map, earlier) and is_map_key(map, later) do
    {:ok, a} = Timestamp.parse(map[earlier])
    {:ok, b} = Timestamp.parse(map[later])

    case Timestamp.compare(a, b) do
      :lt -> map
      :gt -> %{map | earlier => map[later], later => map[earlier]}
      # `modified` is required and may equal `created`; the others may have to differ.
      :eq when later == "modified" -> map
      :eq -> Map.delete(map, later)
    end
  end

  defp put_in_order(_pair, map), do: map

  defp valid(%{"is_family" => true} = map), do: Map.put_new(map, "name", "family")

  defp valid(%{"type" => "marking-definition"} = map),
    do: Map.merge(%{"definition_type" => "x-acme", "definition" => %{"a" => 1}}, map)

  defp valid(%{"extension_properties" => _, "extension_types" => types} = map),
    do: %{map | "extension_types" => ["toplevel-property-extension" | types]}

  defp valid(%{"type" => "file"} = map) when not is_map_key(map, "hashes"),
    do: Map.put_new(map, "name", "a")

  # A defanged value can be any text but the empty one.
  defp valid(%{"defanged" => true, "value" => value} = map), do: %{map | "value" => value <> "."}

  defp valid(%{"type" => type, "value" => _} = map) do
    {^type, _module, specific} = List.keyfind(Stix.Examples.observables(), type, 0)
    Map.merge(map, specific)
  end

  defp valid(map), do: map
end
