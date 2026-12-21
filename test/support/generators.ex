defmodule Stix.Generators do
  @moduledoc false
  # Generates JSON maps for any object module from its property table.

  import ExUnitProperties
  import StreamData

  alias Stix.{Identifier, Timestamp}
  alias Stix.V21.{ObjectTypes, Property}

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

  # The modules of the objects that have versions.
  @spec versioned() :: [module()]
  def versioned do
    for {_type, module} <- Stix.V21.modules(), Stix.Versioned.impl_for(struct(module)), do: module
  end

  # JSON that `new/1` accepts too: `created` and `modified` with milliseconds.
  @spec buildable_object(module()) :: StreamData.t(map())
  def buildable_object(module) do
    map(json_object(module), fn json ->
      Map.new(json, fn
        {key, text} when key in ["created", "modified"] -> {key, milliseconds(text)}
        pair -> pair
      end)
    end)
  end

  defp milliseconds(text) do
    [seconds, fraction] = text |> String.trim_trailing("Z") |> String.split(".") |> pad_split()
    "#{seconds}.#{String.pad_trailing(fraction, 3, "0")}Z"
  end

  defp pad_split([seconds]), do: [seconds, ""]
  defp pad_split(parts), do: parts

  # A valid object followed by up to four versions made with `Stix.new_version/2`,
  # and sometimes revoked at the end.
  @spec version_chain(module()) :: StreamData.t([struct()])
  def version_chain(module) do
    gen all json <- json_object(module),
            labels <- list_of(text(), max_length: 4),
            revoked? <- boolean() do
      {:ok, first} = json |> Map.delete("revoked") |> Stix.V21.decode()

      chain =
        Enum.reduce(labels, [first], fn label, [last | _] = chain ->
          [Stix.new_version!(last, labels: [label]) | chain]
        end)

      chain = if revoked?, do: [Stix.revoke!(hd(chain)) | chain], else: chain
      Enum.reverse(chain)
    end
  end

  # Version chains of up to three objects, and all their versions shuffled
  # together, with some of them more than once.
  @spec version_chains() :: StreamData.t({[[struct()]], [struct()]})
  def version_chains do
    chain = one_of(Enum.map(versioned(), &version_chain/1))

    gen all chains <- list_of(chain, min_length: 1, max_length: 3),
            versions = List.flatten(chains),
            copies <- list_of(member_of(versions), max_length: 3),
            shuffled <- shuffle(versions ++ copies) do
      {chains, shuffled}
    end
  end

  @doc false
  # Valid JSON for `module` with exactly one rule broken, as
  # `{json, kind, path, kept?}`: decoding reports the error at `path`, or keeps
  # the value if `kept?`, and building reports it at `path` or, for a custom
  # name, under `custom`.
  @spec mutation(module()) :: StreamData.t({map(), atom(), Stix.Error.path(), boolean()})
  def mutation(module) do
    gen all json <- buildable_object(module),
            kind <- member_of(mutations(module)),
            name <- custom_name() do
      mutate(kind, json, module, name)
    end
  end

  defp mutations(module) do
    [
      :id_prefix,
      :id_type,
      :modified_before_created,
      :not_utc,
      :malformed_timestamp,
      :without_milliseconds,
      :custom_name,
      :forbidden_ref,
      :selector
    ] ++
      if(required_keys(module) == [], do: [], else: [:missing_required]) ++
      if(List.keymember?(module.__properties__(), :confidence, 0), do: [:confidence], else: [])
  end

  # Required properties that `new/1` does not generate.
  defp required_keys(module) do
    for {_name, :required, _type, key} <- module.__properties__(),
        key not in ~w(type spec_version id created modified),
        do: key
  end

  defp mutate(:id_prefix, json, _module, _name),
    do: {%{json | "id" => String.replace(json["id"], "--", "-")}, :id_prefix, ["id"], false}

  defp mutate(:id_type, json, _module, _name),
    do: {%{json | "id" => Identifier.generate("x-other")}, :id_type, ["id"], false}

  defp mutate(:modified_before_created, json, _module, _name) do
    times = %{"created" => "2016-01-01T00:00:00.001Z", "modified" => "2016-01-01T00:00:00.000Z"}
    {Map.merge(json, times), :modified_before_created, ["modified"], false}
  end

  defp mutate(:not_utc, json, _module, _name),
    do: {%{json | "created" => "2016-01-01T01:00:00.000+01:00"}, :not_utc, ["created"], false}

  defp mutate(:malformed_timestamp, json, _module, _name),
    do:
      {%{json | "modified" => "2016-13-01T00:00:00.000Z"}, :malformed_timestamp, ["modified"],
       false}

  # Decoding keeps `created` without milliseconds, and building rejects it.
  defp mutate(:without_milliseconds, json, _module, _name) do
    times = %{"created" => "2016-01-01T00:00:00Z", "modified" => "2016-01-01T00:00:00.000Z"}
    {Map.merge(json, times), :without_milliseconds, ["created"], true}
  end

  defp mutate(:confidence, json, _module, _name),
    do: {Map.put(json, "confidence", 101), :confidence, ["confidence"], false}

  defp mutate(:custom_name, json, _module, name),
    do: {Map.put(json, String.upcase(name), 1), :custom_name, [String.upcase(name)], false}

  # Sections 5.1 and 5.2: a relationship cannot point at a bundle, and a sighting
  # at a cyber-observable. Elsewhere, `created_by_ref` needs an identity.
  defp mutate(:forbidden_ref, %{"type" => "relationship"} = json, _module, _name),
    do:
      {%{json | "source_ref" => Identifier.generate("bundle")}, :forbidden_ref, ["source_ref"],
       false}

  defp mutate(:forbidden_ref, %{"type" => "sighting"} = json, _module, _name) do
    ref = Identifier.generate("ipv4-addr")
    {%{json | "sighting_of_ref" => ref}, :forbidden_ref, ["sighting_of_ref"], false}
  end

  defp mutate(:forbidden_ref, json, _module, _name) do
    ref = Identifier.generate("malware")
    {Map.put(json, "created_by_ref", ref), :forbidden_ref, ["created_by_ref"], false}
  end

  defp mutate(:selector, json, _module, _name) do
    marking = %{"lang" => "en", "selectors" => ["x_nothing_here"]}

    {Map.put(json, "granular_markings", [marking]), :selector,
     ["granular_markings", 0, "selectors", 0], false}
  end

  defp mutate(:missing_required, json, module, _name) do
    key = module |> required_keys() |> hd()
    {Map.delete(json, key), :missing_required, [key], false}
  end

  @doc false
  # Valid JSON for `module` with a granular marking whose selectors select
  # content of the object, among them a list in a custom property. Returns the
  # JSON and every selector it could have.
  @spec marked_object(module()) :: StreamData.t({map(), [String.t()]})
  def marked_object(module) do
    gen all json <- buildable_object(module),
            items <- list_of(json_value(), min_length: 1, max_length: 3),
            json = json |> Map.delete("granular_markings") |> Map.put("x_items_v", items),
            paths = selectors(json),
            selectors <- uniq_list_of(member_of(paths), min_length: 1, max_length: 3) do
      marking = %{"lang" => "en", "selectors" => selectors}
      {Map.put(json, "granular_markings", [marking]), paths}
    end
  end

  # The selectors of all the content of a JSON value (section 7.2.3).
  @spec selectors(term()) :: [String.t()]
  def selectors(json) do
    json |> paths() |> Enum.map(&Enum.join(&1, ".")) |> Enum.filter(&selector?/1)
  end

  defp paths(%{} = map) do
    for {key, value} <- map, path <- [[] | paths(value)], do: [key | path]
  end

  defp paths(list) when is_list(list) do
    for {value, index} <- Enum.with_index(list),
        path <- [[] | paths(value)],
        do: ["[#{index}]" | path]
  end

  defp paths(_value), do: []

  defp selector?(selector), do: match?({:ok, _}, Property.cast(:selector, selector))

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
    end)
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
