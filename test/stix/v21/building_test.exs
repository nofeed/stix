defmodule Stix.V21.BuildingTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [minimal: 1, round_trip: 1]

  alias Stix.{Error, Timestamp, V21}

  alias Stix.V21.{
    AttackPattern,
    Bundle,
    ExternalReference,
    GranularMarking,
    Identity,
    KillChainPhase,
    MarkingDefinition,
    Unsupported,
    Vocabulary
  }

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"

  test "new/1 reports unknown attributes instead of treating them as custom" do
    assert {:error, %Error{reason: :unknown_property, path: ["nmae"]}} =
             Identity.new(nmae: "ACME")
  end

  test "new/1 reports unknown names also when the value is nil, and names that are not atoms" do
    assert {:error, %Error{reason: :unknown_property, path: ["nmae"]}} =
             Identity.new(name: "ACME", nmae: nil)

    for name <- [nil, :__struct__] do
      expected = {:error, %Error{reason: :unknown_property, path: [Atom.to_string(name)]}}
      identity = Identity.new!(name: "ACME")
      assert Identity.new([{:name, "ACME"}, {name, Date}]) == expected
      assert Stix.new_version(identity, [{name, Date}]) == expected
      assert Bundle.new([{name, Date}]) == expected
    end

    for attributes <- [%{"name" => "ACME"}, [{"name", nil}], [{{1}, 1}]] do
      assert {:error, %Error{reason: {:expected, :atom_keys}}} = Identity.new(attributes)
    end
  end

  test "new/1 generates what is nil" do
    nils = [id: nil, created: nil, modified: nil]
    assert {:ok, %{id: "identity--" <> _} = identity} = Identity.new([name: "ACME"] ++ nils)
    assert identity.created == identity.modified
    assert {:ok, %{id: "bundle--" <> _}} = Bundle.new(id: nil)
  end

  test "values that JSON cannot have are errors with a readable message" do
    reference = %{"source_name" => "a", "description" => "b"}

    for {attributes, expected, path} <- [
          {[labels: ["a" | "b"]], :list, ["labels"]},
          {[labels: "a"], :list, ["labels"]},
          {[extensions: %{{1} => 1}], :map_with_string_keys, ["extensions"]},
          {[external_references: [%{source_name: "a", url: "http://x"}]], :map_with_string_keys,
           ["external_references", 0]},
          {[external_references: [Map.put(reference, {1}, 1)]], :map_with_string_keys,
           ["external_references", 0]},
          {[external_references: [Map.put(reference, "hashes", %{{1} => "x"})]],
           :map_with_string_keys, ["external_references", 0, "hashes"]}
        ] do
      assert {:error, %Error{reason: {:expected, ^expected}, path: ^path} = error} =
               Identity.new([name: "A"] ++ attributes)

      refute Exception.message(error) =~ "while retrieving"
    end
  end

  describe "an indicator's pattern when building" do
    defp indicator(pattern, type \\ "stix") do
      V21.Indicator.new(
        pattern: pattern,
        pattern_type: type,
        valid_from: ~U[2016-01-01 00:00:00Z]
      )
    end

    test "is parsed when the pattern type is stix" do
      assert {:ok, _indicator} = indicator("[file:name = 'a']")

      assert {:error, %Error{reason: :invalid_pattern, path: ["pattern"], position: 11}} =
               indicator("[file:name 'a']")
    end

    test "refuses a constant other than text after ISSUBSET" do
      assert {:error, %Error{reason: :invalid_pattern, path: ["pattern"], position: 26}} =
               indicator("[ipv4-addr:value ISSUBSET 10]")
    end

    test "may use what parsing does not support yet, or another language" do
      assert {:ok, _indicator} = indicator("[file:size > 10]")
      assert {:ok, _indicator} = indicator("not a stix pattern", "yara")
    end

    test "is checked in new versions, but not when decoding" do
      {:ok, indicator} = indicator("[file:name = 'a']")

      assert {:error, %Error{reason: :invalid_pattern}} =
               Stix.Versioned.new_version(indicator, pattern: "[")

      json = minimal("indicator") |> Map.put("pattern", "[")
      assert {:ok, _indicator} = V21.decode(json)
    end
  end

  describe "names with a suffix when building" do
    test "need the kind of value that the suffix says, at any depth" do
      id = "identity--#{@uuid}"
      identifier = {:expected, {:identifier, {:except, []}}}

      # The custom properties, the error, and the path of the name that is listed.
      for {custom, reason, path, listed} <- [
            {%{"x_a_ref" => "a"}, identifier, ["x_a_ref"], ["x_a_ref"]},
            {%{"x_a_refs" => [id, "a"]}, identifier, ["x_a_refs", 1], ["x_a_refs"]},
            {%{"x_a_refs" => []}, :empty, ["x_a_refs"], ["x_a_refs"]},
            {%{"x_a_hex" => "abc"}, {:expected, :hex}, ["x_a_hex"], ["x_a_hex"]},
            {%{"x_a_bin" => "a"}, {:expected, :binary}, ["x_a_bin"], ["x_a_bin"]},
            {%{"x_a_enc" => "utf-8"}, {:without, "x_a"}, ["x_a_enc"], ["x_a_enc"]},
            {%{"x_a" => [%{"b_ref" => 1}]}, identifier, ["x_a", 0, "b_ref"], ["x_a", 0, "b_ref"]}
          ] do
        assert {:error, %Error{reason: ^reason, path: found}} =
                 Identity.new(name: "a", custom: custom)

        assert found == ["custom" | path]

        # Decoding keeps them, and lists each name.
        {:ok, identity} = V21.decode(Map.merge(minimal("identity"), custom))
        assert Vocabulary.non_suggested(identity) == [{["custom" | listed], List.last(listed)}]
      end

      valid = %{
        "x_a_ref" => id,
        "x_a_refs" => [id],
        "x_a_hex" => "ab",
        "x_a_bin" => "YWI=",
        "x_a" => "b",
        "x_a_enc" => "utf-8"
      }

      assert {:ok, _identity} = Identity.new(name: "a", custom: valid)
    end

    test "only the first in each custom property and extension is listed" do
      key = "extension-definition--#{@uuid}"

      json =
        minimal("identity")
        |> Map.put("x_a", %{"b_ref" => 1, "c" => [%{"d_hex" => "z"}]})
        |> Map.put("x_e_ref", 2)
        |> Map.put("extensions", %{
          key => %{"extension_type" => "property-extension", "f_bin" => "!", "g_ref" => 3}
        })

      {:ok, identity} = V21.decode(json)

      assert Vocabulary.non_suggested(identity) == [
               {["custom", "x_a", "b_ref"], "b_ref"},
               {["custom", "x_e_ref"], "x_e_ref"},
               {["extensions", key, "f_bin"], "f_bin"},
               {["extensions", key], key}
             ]
    end

    test "an encoding can be of a property that is not custom" do
      assert {:ok, _identity} =
               Identity.new(name: "a", description: "b", custom: %{"description_enc" => "utf-8"})

      assert {:error, %Error{reason: {:without, "description"}}} =
               Identity.new(name: "a", custom: %{"description_enc" => "utf-8"})
    end

    test "are checked in extensions, but not in the objects of a bundle" do
      key = "extension-definition--#{@uuid}"
      extensions = %{key => %{"extension_type" => "property-extension", "rank_ref" => 5}}

      assert {:error, %Error{path: ["extensions", ^key, "rank_ref"]}} =
               Identity.new(name: "a", extensions: extensions)

      {:ok, identity} = V21.decode(Map.put(minimal("identity"), "extensions", extensions))
      assert {:ok, _bundle} = Bundle.new(objects: [identity])
    end
  end

  describe "created and modified when building" do
    test "take a DateTime of any precision, with at least milliseconds" do
      for {created, modified, created_text, modified_text} <- [
            {~U[2016-01-01 00:00:00Z], ~U[2016-01-02 00:00:00Z], "00.000Z", "00.000Z"},
            {~U[2016-01-01 00:00:00.1Z], ~U[2016-01-02 00:00:01.2Z], "00.100Z", "01.200Z"},
            {~U[2016-01-01 00:00:00.12Z], ~U[2016-01-02 00:00:00.00Z], "00.120Z", "00.000Z"},
            {~U[2016-01-01 00:00:00.123Z], ~U[2016-01-02 00:00:00.120Z], "00.123Z", "00.120Z"},
            {~U[2016-01-01 00:00:00.123456Z], ~U[2016-01-02 00:00:00.123000Z], "00.123456Z",
             "00.123000Z"}
          ] do
        assert {:ok, identity} = Identity.new(name: "A", created: created)
        assert to_string(identity.created) == "2016-01-01T00:00:" <> created_text
        assert identity.modified == identity.created

        assert {:ok, version} = Stix.new_version(identity, modified: modified)
        assert to_string(version.modified) == "2016-01-02T00:00:" <> modified_text
        assert Stix.decode(Stix.encode!(version)) == {:ok, version}

        marking = [created: created, extensions: %{"x-acme-ext" => %{}}]
        assert MarkingDefinition.new!(marking).created == identity.created
      end
    end

    test "are errors as text or Stix.Timestamp without milliseconds" do
      identity = Identity.new!(name: "A", created: ~U[2016-01-01 00:00:00Z])

      for text <- ["2016-01-02T00:00:00Z", "2016-01-02T00:00:00.12Z"],
          {:ok, timestamp} = Timestamp.parse(text),
          value <- [text, timestamp] do
        expected = &{:error, %Error{reason: {:expected, :millisecond_timestamp}, path: [&1]}}
        assert Identity.new(name: "A", created: value) == expected.("created")
        assert Stix.new_version(identity, modified: value) == expected.("modified")
      end
    end
  end

  describe "created and modified with less than milliseconds when decoding" do
    test "are kept as written, and listed" do
      times = %{"created" => "2016-04-06T20:03:00Z", "modified" => "2016-04-06T20:03:00.12Z"}
      json = Map.merge(minimal("identity"), times)
      assert {:ok, identity} = V21.decode(json)
      assert round_trip(identity) == json

      listed = [
        {["created"], "2016-04-06T20:03:00Z"},
        {["modified"], "2016-04-06T20:03:00.12Z"}
      ]

      assert Vocabulary.non_suggested(identity) == listed

      # Like reserved names, they may be republished in a bundle.
      for object <- [identity, json] do
        bundle = Bundle.new!(objects: [object])
        assert round_trip(bundle)["objects"] == [json]

        assert Vocabulary.non_suggested(bundle) ==
                 for({path, term} <- listed, do: {["objects", 0 | path], term})
      end
    end

    test "still have to be valid timestamps in order" do
      json = minimal("identity")

      for invalid <- ["2016-04-06", "2016-04-06T20:03:00", 1] do
        expected = %Error{reason: {:expected, :millisecond_timestamp}, path: ["created"]}
        assert V21.decode(Map.put(json, "created", invalid)) == {:error, expected}
      end

      assert {:error, %Error{reason: {:not_before, "created"}}} =
               V21.decode(Map.put(json, "modified", "2016-04-06T20:03:47Z"))
    end

    test "can have new versions, which have milliseconds" do
      for modified <- ["2016-04-06T20:03:48Z", "2999-01-01T00:00:00Z", "2999-01-01T00:00:00.1Z"] do
        times = %{"created" => "2016-04-06T20:03:48Z", "modified" => modified}
        identity = V21.decode!(Map.merge(minimal("identity"), times))
        assert {:ok, version} = Stix.new_version(identity, name: "B")
        assert version.created == identity.created
        assert byte_size(version.modified.fraction) == 3
        assert Stix.compare_versions(version, identity) == {:ok, :gt}
        assert {:ok, _} = Stix.revoke(identity)
      end
    end
  end

  test "unsupported objects cannot be built with the reserved type action" do
    id = "action--#{@uuid}"

    assert Unsupported.new(type: "action", id: id) ==
             {:error, %Error{reason: :reserved, path: ["type"]}}

    assert {:ok, %Unsupported{} = object} = V21.decode(%{"type" => "action", "id" => id})
    assert Bundle.new!(objects: [object]).objects == [object]
  end

  describe "values that are not JSON when building" do
    # Each with the path of the part that is wrong.
    @not_json [
      {{1, 2}, []},
      {:atom, []},
      {<<255>>, []},
      {~U[2016-01-01 00:00:00Z], []},
      {%Timestamp{seconds: "2016-01-01T00:00:00"}, []},
      {[1 | 2], []},
      {%{a: 1}, []},
      {%{<<255>> => 1}, []},
      {[1, %{"a" => [nil, {1}]}], [1, "a", 1]}
    ]

    test "are errors in custom properties, extensions and definitions" do
      identity = Identity.new!(name: "A")

      for {value, rest} <- [{self(), []} | @not_json] do
        error = &{:error, %Error{reason: {:expected, :json_value}, path: &1 ++ rest}}
        custom = [custom: %{"x_t" => value}]
        assert Identity.new([name: "A"] ++ custom) == error.(["custom", "x_t"])
        assert Stix.new_version(identity, custom) == error.(["custom", "x_t"])
        assert Bundle.new(custom) == error.(["custom", "x_t"])

        note = [type: "note", id: "note--#{@uuid}"] ++ custom
        assert Unsupported.new(note) == error.(["custom", "x_t"])

        extensions = %{"x-acme-ext" => value}
        path = ["extensions", "x-acme-ext"]
        assert Identity.new(name: "A", extensions: extensions) == error.(path)
        assert MarkingDefinition.new(extensions: extensions) == error.(path)

        definition = [definition_type: "x", definition: %{"x" => value}]
        assert MarkingDefinition.new(definition) == error.(["definition", "x"])
      end

      {:error, error} = Identity.new(name: "A", custom: %{"x_t" => {1, 2}})
      assert Exception.message(error) == "custom.x_t: expected a JSON value"
    end

    test "are errors in nested values and in the objects of a bundle" do
      reference = %{"source_name" => "a", "description" => "b"}
      identity = Identity.new!(name: "A")

      for {value, rest} <- @not_json do
        error = &{:error, %Error{reason: {:expected, :json_value}, path: &1 ++ rest}}
        custom = %{"x_t" => value}
        path = ["external_references", 1, "custom", "x_t"]

        for invalid <- [
              Map.merge(reference, custom),
              %{ExternalReference.new!(source_name: "a", description: "b") | custom: custom}
            ] do
          references = [reference, invalid]
          assert Identity.new(name: "A", external_references: references) == error.(path)

          objects = [identity, %{identity | external_references: references}]
          assert Bundle.new(objects: objects) == error.(["objects", 1 | path])
        end

        for object <- [%{identity | custom: custom}, Map.merge(minimal("identity"), custom)] do
          assert Bundle.new(objects: [object]) == error.(["objects", 0, "custom", "x_t"])
        end

        extended = %{identity | extensions: %{"x-acme-ext" => value}}

        assert Bundle.new(objects: [extended]) ==
                 error.(["objects", 0, "extensions", "x-acme-ext"])
      end
    end

    test "are located also in an object with granular markings" do
      marking = GranularMarking.new!(lang: "en", selectors: ["name"])
      attributes = [name: "A", custom: %{"x_t" => [{1}]}, granular_markings: [marking]]
      path = ["custom", "x_t", 0]

      assert Identity.new(attributes) ==
               {:error, %Error{reason: {:expected, :json_value}, path: path}}
    end

    test "do not include any JSON value" do
      value = %{
        "" => [],
        "A b" => %{},
        "c" => [nil, true, false, 1, -1.5, "é", [[%{"d" => nil}]]]
      }

      attributes = [
        name: "A",
        custom: %{"x_t" => value},
        extensions: %{"x-acme-ext" => value, "y-ext" => nil}
      ]

      assert {:ok, identity} = Identity.new(attributes)
      assert Stix.decode(Stix.encode!(identity)) == {:ok, identity}
      assert {:ok, %{custom: %{"x_t" => ^value}}} = Stix.new_version(identity, name: "B")
      assert Bundle.new!(objects: [identity]).objects == [identity]
    end
  end

  describe "custom properties when building" do
    test "cannot have a standard name" do
      identity = Identity.new!(name: "A")

      for name <- ["name", "id", "type", "created_by_ref", "revoked", "description"] do
        expected = %Error{reason: :standard_property, path: ["custom", name]}
        assert Identity.new(name: "A", custom: %{name => "B"}) == {:error, expected}
        assert Stix.new_version(identity, custom: %{name => "B"}) == {:error, expected}
      end

      phase = [kill_chain_name: "a", phase_name: "b", custom: %{"phase_name" => "c"}]
      assert {:error, %Error{reason: :standard_property}} = KillChainPhase.new(phase)
    end

    test "cannot have a malformed name, which is reported inside custom" do
      reference = ExternalReference.new!(source_name: "a", description: "b")
      expected = %Error{reason: {:expected, :property_name}, path: ["custom", "x-y"]}
      identity = Identity.new!(name: "A")

      assert Identity.new(name: "A", custom: %{"x-y" => 1}) == {:error, expected}
      assert Stix.new_version(identity, custom: %{"x-y" => 1}) == {:error, expected}

      nested = [%{reference | custom: %{"x-y" => 1}}]

      assert Identity.new(name: "A", external_references: nested) ==
               {:error, %{expected | path: ["external_references", 0, "custom", "x-y"]}}

      assert {:error, %Error{path: ["x-y"]}} = V21.decode(Map.put(minimal("identity"), "x-y", 1))
    end

    test "must be a map with string keys" do
      for custom <- ["x", [x_foo: 1], %{x_foo: 1}, ~D[2016-01-01]] do
        assert {:error, %Error{reason: {:expected, :map_with_string_keys}, path: ["custom"]}} =
                 Identity.new(name: "A", custom: custom)
      end
    end

    test "cannot have a reserved name, but decoding keeps and lists it" do
      for name <- ["severity", "username", "phone_numbers", "action", "defanged"] do
        json = Map.put(minimal("identity"), name, true)
        assert {:ok, identity} = V21.decode(json)
        assert round_trip(identity) == json
        assert Vocabulary.non_suggested(identity) == [{["custom", name], name}]

        assert Vocabulary.non_suggested(Bundle.new!(objects: [identity])) == [
                 {["objects", 0, "custom", name], name}
               ]

        expected = {:error, %Error{reason: :reserved, path: ["custom", name]}}
        assert Identity.new(name: "A", custom: %{name => true}) == expected
        assert Stix.new_version(identity, name: "B") == expected
        assert {:ok, _} = Stix.new_version(identity, custom: %{})
      end

      assert {:ok, _} = Identity.new(name: "A", custom: %{"phone_number" => "1"})
    end

    test "is checked in nested values, given as maps or as structs" do
      reference = %{"source_name" => "a", "description" => "b", "severity" => 1}
      phase = %{"kill_chain_name" => "a", "phase_name" => "b", "defanged" => true}
      path = ["external_references", 1, "custom", "severity"]
      expected = {:error, %Error{reason: :reserved, path: path}}
      ok = Map.delete(reference, "severity")

      for value <- [reference, ExternalReference.decode!(reference)] do
        assert Identity.new(name: "A", external_references: [ok, value]) == expected
      end

      assert {:error, %Error{reason: :reserved, path: ["kill_chain_phases", 0, "custom", _]}} =
               AttackPattern.new(name: "A", kill_chain_phases: [phase])

      json = Map.put(minimal("identity"), "external_references", [ok, reference])
      assert {:ok, received} = V21.decode(json)
      assert Stix.new_version(received, name: "B") == expected
      assert Stix.revoke(received) == expected
      assert {:ok, _} = Stix.new_version(received, external_references: [ok])

      # A bundle can republish objects that someone else made.
      assert {:ok, %Bundle{objects: [^received]}} = Bundle.new(objects: [received])
      assert {:ok, %Bundle{objects: [^received]}} = Bundle.new(objects: [json])
      assert {:error, %Error{reason: :reserved}} = Bundle.new(custom: %{"severity" => 1})
    end

    test "cannot have a standard name in a nested struct" do
      reference = ExternalReference.new!(source_name: "a", description: "b")

      for {custom, reason, path} <- [
            {%{"url" => "http://x"}, :standard_property, ["custom", "url"]},
            {%{url: "http://x"}, {:expected, :map_with_string_keys}, ["custom"]},
            {nil, {:expected, :map_with_string_keys}, ["custom"]}
          ] do
        assert Identity.new(name: "A", external_references: [%{reference | custom: custom}]) ==
                 {:error, %Error{reason: reason, path: ["external_references", 0 | path]}}
      end
    end

    test "is checked in structs placed in a bundle, apart from reserved names" do
      identity = Identity.new!(name: "A")
      note = Unsupported.new!(type: "note", id: "note--#{@uuid}")
      not_a_map = {:expected, :map_with_string_keys}

      for {object, custom, reason, path} <- [
            {identity, %{"name" => "B"}, :standard_property, ["name"]},
            {identity, %{"description" => "B"}, :standard_property, ["description"]},
            {identity, nil, not_a_map, []},
            {identity, "x", not_a_map, []},
            {identity, [x_foo: 1], not_a_map, []},
            {identity, ~D[2016-01-01], not_a_map, []},
            {note, %{"id" => "x"}, :standard_property, ["id"]},
            {note, %{x_foo: 1}, not_a_map, []}
          ] do
        object = %{object | custom: custom}
        error = %Error{reason: reason, path: ["custom" | path]}

        assert V21.decode(object) == {:error, error}
        assert object.__struct__.decode(object) == {:error, error}

        assert Bundle.new(objects: [object]) ==
                 {:error, %{error | path: ["objects", 0 | error.path]}}
      end
    end

    test "a bundle's own custom properties are checked" do
      for {custom, reason, path} <- [
            {%{"objects" => []}, :standard_property, ["custom", "objects"]},
            {%{x_foo: 1}, {:expected, :map_with_string_keys}, ["custom"]},
            {"x", {:expected, :map_with_string_keys}, ["custom"]}
          ] do
        assert Bundle.new(custom: custom) == {:error, %Error{reason: reason, path: path}}
      end
    end

    test "unsupported objects keep any JSON name, and only those" do
      note = %{"type" => "note", "id" => "note--#{@uuid}"}
      json = Map.merge(note, %{"__struct__" => "x", "custom" => 1})

      assert {:ok, object} = V21.decode(json)
      assert {:ok, bundle} = Bundle.new(objects: [object])
      assert round_trip(bundle)["objects"] == [json]

      assert Bundle.new(objects: [Map.put(note, :id, "duplicate")]) ==
               {:error,
                %Error{
                  reason: {:expected, :map_with_string_keys},
                  path: ["objects", 0]
                }}
    end

    test "nil means no custom properties" do
      identity = Identity.new!(name: "A", custom: %{"x_foo" => 1})

      assert {:ok, %{custom: custom}} = Stix.new_version(identity, custom: nil)
      assert custom == %{}
      assert {:ok, %{custom: ^custom}} = Stix.revoke(%{identity | custom: nil})
    end

    test "defanged is allowed on unsupported objects, which include cyber-observables" do
      mutex = [type: "mutex", id: "mutex--#{@uuid}", custom: %{"defanged" => true}]
      assert {:ok, object} = Unsupported.new(mutex)
      assert Vocabulary.non_suggested(object) == []

      severity = Keyword.put(mutex, :custom, %{"severity" => 1})

      assert {:error, %Error{reason: :reserved, path: ["custom", "severity"]}} =
               Unsupported.new(severity)
    end

    test "structs are not extensions or hashes" do
      for struct <- [~D[2016-01-01], MapSet.new([1])] do
        assert {:error, %Error{path: ["extensions"]}} =
                 Identity.new(name: "A", extensions: struct)

        reference = [source_name: "a", description: "b", hashes: struct]
        assert {:error, %Error{path: ["hashes"]}} = ExternalReference.new(reference)
      end
    end
  end
end
