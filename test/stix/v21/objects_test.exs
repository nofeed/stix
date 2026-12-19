defmodule Stix.V21.ObjectsTest do
  @moduledoc """
  Fixtures:

    * `test/fixtures/oasis/*.json`: the official examples, copied unchanged from
      https://github.com/oasis-open/cti-stix2-json-schemas (`examples/`), commit
      9af1db41b7b86c06324f899649ae83480134f66e, under the BSD license beside them.
    * `test/fixtures/spec-examples.json`: the examples printed in sections 4 and 5 of
      https://docs.oasis-open.org/cti/stix/v2.1/stix-v2.1.html (Errata 01). The
      OASIS repository has no sighting example.
  """
  use ExUnit.Case, async: true

  doctest Stix.V21
  doctest Stix.V21.AttackPattern
  doctest Stix.V21.Bundle
  doctest Stix.V21.ExternalReference
  doctest Stix.V21.GranularMarking
  doctest Stix.V21.Identity
  doctest Stix.V21.Indicator
  doctest Stix.V21.KillChainPhase
  doctest Stix.V21.Malware
  doctest Stix.V21.Relationship
  doctest Stix.V21.Sighting
  doctest Stix.V21.ThreatActor
  doctest Stix.V21.Unsupported
  doctest Stix.V21.Vocabulary

  alias Stix.{Error, V21}

  alias Stix.V21.{
    AttackPattern,
    Bundle,
    ExternalReference,
    Identity,
    Indicator,
    KillChainPhase,
    Malware,
    Relationship,
    Sighting,
    ThreatActor,
    Unsupported,
    Vocabulary
  }

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"
  @common ~w(type spec_version id created modified)

  # Type, module, and the required specific properties with a valid value each,
  # written from the property tables of the specification.
  @objects [
    {"attack-pattern", AttackPattern, %{"name" => "Spear Phishing"}},
    {"identity", Identity, %{"name" => "ACME"}},
    {"indicator", Indicator,
     %{
       "pattern" => "[file:name = 'a']",
       "pattern_type" => "stix",
       "valid_from" => "2016-01-01T00:00:00Z"
     }},
    {"malware", Malware, %{"is_family" => false}},
    {"relationship", Relationship,
     %{
       "relationship_type" => "uses",
       "source_ref" => "malware--#{@uuid}",
       "target_ref" => "ipv4-addr--28bb3599-77cd-5a82-a950-b5bc3caf07c4"
     }},
    {"sighting", Sighting, %{"sighting_of_ref" => "indicator--#{@uuid}"}},
    {"threat-actor", ThreatActor, %{"name" => "Evil Org"}}
  ]

  for {type, module, specific} <- @objects do
    describe type do
      test "decodes with only required properties" do
        module = unquote(module)
        json = minimal(unquote(type))
        assert {:ok, %{__struct__: ^module} = object} = V21.decode(json)
        assert round_trip(object) == json
      end

      for name <- @common ++ Map.keys(specific) do
        test "requires #{name}" do
          json = Map.delete(minimal(unquote(type)), unquote(name))
          assert_error(json, :required, [unquote(name)])
        end

        test "rejects null #{name}" do
          json = Map.put(minimal(unquote(type)), unquote(name), nil)
          # A null type selects no module, so it is reported by the fallback.
          assert {:error, %Error{path: [unquote(name)]}} = V21.decode(json)
        end
      end

      test "validates the common properties" do
        json = minimal(unquote(type))

        for {name, invalid} <- [
              {"spec_version", "2.0"},
              {"id", "tool--#{@uuid}"},
              {"created", "2016-01-01T00:00:00.00Z"},
              {"modified", "2016-01-01T00:00:00Z"},
              {"created_by_ref", "tool--#{@uuid}"},
              {"revoked", "false"},
              {"labels", []},
              {"confidence", 101},
              {"confidence", -1},
              {"confidence", 50.0},
              {"lang", "not a language"},
              {"object_marking_refs", []},
              {"extensions", %{}}
            ] do
          assert {:error, %Error{path: [^name]}} = V21.decode(Map.put(json, name, invalid))
        end

        assert_error(Map.put(json, "labels", ["a", 1]), {:expected, :string}, ["labels", 1])
        earlier = Map.put(json, "modified", "2015-01-01T00:00:00.000Z")
        assert_error(earlier, {:not_before, "created"}, ["modified"])
      end

      test "returns an error, never raises, for any JSON value in any property" do
        json = minimal(unquote(type))
        reference = %{"source_name" => "a", "url" => "http://a"}

        for value <- [nil, true, 1, 1.5, "a", "", [], ["a"], [nil], [%{}], %{}, %{"a" => 1}] do
          for {name, _presence, _type} <- unquote(module).__properties__() do
            name = Atom.to_string(name)

            case V21.decode(Map.put(json, name, value)) do
              {:ok, object} -> assert Map.fetch!(round_trip(object), name) == value
              {:error, %Error{path: path}} -> assert path != []
            end
          end

          for name <- ["source_name", "url", "hashes", "description", "external_id"] do
            references = [Map.put(reference, name, value)]
            result = V21.decode(Map.put(json, "external_references", references))
            assert match?({:ok, _}, result) or match?({:error, %Error{path: [_ | _]}}, result)
          end
        end
      end

      test "can be versioned and revoked" do
        object = V21.decode!(minimal(unquote(type)))
        assert {:ok, %unquote(module){} = version} = Stix.new_version(object, labels: ["a"])
        assert Stix.compare_versions(object, version) == {:ok, :lt}

        assert {:error, %Error{reason: :revoked}} =
                 version |> Stix.revoke!() |> Stix.new_version([])
      end

      test "keeps custom properties unchanged" do
        custom = %{"x_acme_score" => %{"a" => [1, nil, 2.5]}, "rank" => nil}
        json = Map.merge(minimal(unquote(type)), custom)
        assert {:ok, object} = V21.decode(json)
        assert object.custom == custom
        assert round_trip(object) == json

        for name <- ["ab", "X_acme", "1ab", "x-acme", "x_é", String.duplicate("a", 251)] do
          assert_error(Map.put(json, name, 1), {:expected, :property_name}, [name])
        end
      end
    end
  end

  test "new/1 reports unknown attributes instead of treating them as custom" do
    assert {:error, %Error{reason: :unknown_property, path: ["nmae"]}} =
             Identity.new(nmae: "ACME")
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

    test "must be a map with string keys" do
      for custom <- ["x", [x_foo: 1], %{x_foo: 1}, ~D[2016-01-01]] do
        assert {:error, %Error{reason: {:expected, :map_with_string_keys}, path: ["custom"]}} =
                 Identity.new(name: "A", custom: custom)
      end
    end

    test "cannot have a reserved name, but decoding keeps and lists it" do
      for name <- ["severity", "username", "phone_number", "action", "defanged"] do
        json = Map.put(minimal("identity"), name, true)
        assert {:ok, identity} = V21.decode(json)
        assert round_trip(identity) == json
        assert Vocabulary.non_suggested(identity) == [{[], name}]

        assert Vocabulary.non_suggested(Bundle.new!(objects: [identity])) == [
                 {["objects", 0], name}
               ]

        expected = {:error, %Error{reason: :reserved, path: ["custom", name]}}
        assert Identity.new(name: "A", custom: %{name => true}) == expected
        assert Stix.new_version(identity, name: "B") == expected
        assert {:ok, _} = Stix.new_version(identity, custom: %{})
      end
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
      tool = Unsupported.new!(type: "tool", id: "tool--#{@uuid}")
      not_a_map = {:expected, :map_with_string_keys}

      for {object, custom, reason, path} <- [
            {identity, %{"name" => "B"}, :standard_property, ["name"]},
            {identity, %{"description" => "B"}, :standard_property, ["description"]},
            {identity, nil, not_a_map, []},
            {identity, "x", not_a_map, []},
            {identity, [x_foo: 1], not_a_map, []},
            {identity, ~D[2016-01-01], not_a_map, []},
            {tool, %{"id" => "x"}, :standard_property, ["id"]},
            {tool, %{x_foo: 1}, not_a_map, []}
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
      tool = %{"type" => "tool", "id" => "tool--#{@uuid}"}
      json = Map.merge(tool, %{"__struct__" => "x", "custom" => 1})

      assert {:ok, object} = V21.decode(json)
      assert {:ok, bundle} = Bundle.new(objects: [object])
      assert round_trip(bundle)["objects"] == [json]

      assert Bundle.new(objects: [Map.put(tool, :id, "duplicate")]) ==
               {:error,
                %Error{
                  reason: {:expected, :map_with_string_keys},
                  path: ["objects", 0, "custom"]
                }}
    end

    test "nil means no custom properties" do
      identity = Identity.new!(name: "A", custom: %{"x_foo" => 1})

      assert {:ok, %{custom: custom}} = Stix.new_version(identity, custom: nil)
      assert custom == %{}
      assert {:ok, %{custom: ^custom}} = Stix.revoke(%{identity | custom: nil})
    end

    test "defanged is allowed on unsupported objects, which include cyber-observables" do
      file = [type: "file", id: "file--#{@uuid}", custom: %{"defanged" => true}]
      assert {:ok, object} = Unsupported.new(file)
      assert Vocabulary.non_suggested(object) == []

      severity = Keyword.put(file, :custom, %{"severity" => 1})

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

  describe "constraints" do
    test "indicator: valid_until is later than valid_from" do
      json = minimal("indicator")
      assert {:ok, _} = V21.decode(Map.put(json, "valid_until", "2016-01-01T00:00:00.1Z"))
      same = Map.put(json, "valid_until", "2016-01-01T00:00:00.000Z")
      assert_error(same, {:after, "valid_from"}, ["valid_until"])
    end

    test "relationship: stop_time is later than start_time" do
      json = Map.put(minimal("relationship"), "start_time", "2016-01-01T00:00:00Z")
      assert {:ok, _} = V21.decode(Map.put(json, "stop_time", "2016-01-02T00:00:00Z"))
      same = Map.put(json, "stop_time", "2016-01-01T00:00:00Z")
      assert_error(same, {:after, "start_time"}, ["stop_time"])
    end

    test "last_seen is not earlier than first_seen" do
      for type <- ["malware", "sighting", "threat-actor"] do
        json = Map.put(minimal(type), "first_seen", "2016-01-02T00:00:00Z")
        assert {:ok, _} = V21.decode(Map.put(json, "last_seen", "2016-01-02T00:00:00Z"))
        earlier = Map.put(json, "last_seen", "2016-01-01T00:00:00Z")
        assert_error(earlier, {:not_before, "first_seen"}, ["last_seen"])
      end
    end

    test "malware: a family has a name" do
      family = Map.put(minimal("malware"), "is_family", true)
      assert_error(family, :required, ["name"])
      assert {:ok, _} = V21.decode(Map.put(family, "name", "Zeus"))
    end

    test "relationship_type is limited to a-z, 0-9 and hyphen" do
      for invalid <- ["Uses", "used_by", "used by", ""] do
        json = Map.put(minimal("relationship"), "relationship_type", invalid)
        assert_error(json, {:expected, :relationship_type}, ["relationship_type"])
      end
    end

    test "references only point to allowed types" do
      for {type, name, valid, invalid} <- [
            {"relationship", "source_ref", ~w(tool file x-acme), ~w(sighting marking-definition)},
            {"relationship", "target_ref", ~w(tool file x-acme), ~w(relationship bundle)},
            {"sighting", "sighting_of_ref", ~w(malware x-acme), ~w(file relationship bundle)}
          ] do
        for t <- valid,
            do: assert({:ok, _} = V21.decode(Map.put(minimal(type), name, "#{t}--#{@uuid}")))

        for t <- invalid do
          assert {:error, %Error{path: [^name]}} =
                   V21.decode(Map.put(minimal(type), name, "#{t}--#{@uuid}"))
        end
      end

      for {type, name, valid} <- [
            {"malware", "operating_system_refs", ~w(software)},
            {"malware", "sample_refs", ~w(file artifact)},
            {"sighting", "observed_data_refs", ~w(observed-data)},
            {"sighting", "where_sighted_refs", ~w(identity location)},
            {"identity", "object_marking_refs", ~w(marking-definition)}
          ] do
        ids = for t <- valid, do: "#{t}--#{@uuid}"
        assert {:ok, _} = V21.decode(Map.put(minimal(type), name, ids))
        invalid = Map.put(minimal(type), name, ids ++ ["tool--#{@uuid}"])
        assert {:error, %Error{path: [^name, index]}} = V21.decode(invalid)
        assert index == length(ids)
      end
    end

    test "sighting: count and summary" do
      json = minimal("sighting")

      for count <- [0, 999_999_999],
          do: assert({:ok, _} = V21.decode(Map.put(json, "count", count)))

      for count <- [-1, 1_000_000_000, "1"],
          do: assert({:error, _} = V21.decode(Map.put(json, "count", count)))

      assert {:ok, %{summary: false}} = V21.decode(Map.put(json, "summary", false))
      assert_error(Map.put(json, "summary", "false"), {:expected, :boolean}, ["summary"])
    end

    test "attack-pattern: CAPEC references" do
      for {source, id, valid?} <- [
            {"capec", "CAPEC-163", true},
            {"capec", "163", false},
            {"capec", nil, false},
            {"capec", "xCAPEC-163", false},
            {"capec", "CAPEC-163x", false},
            {"other", "CAPEC-163", true},
            {"other", "163", true}
          ] do
        reference = %{"source_name" => source, "description" => "a", "external_id" => id}
        references = [Map.reject(reference, fn {_name, value} -> value == nil end)]
        result = V21.decode(Map.put(minimal("attack-pattern"), "external_references", references))
        assert match?({:ok, _}, result) == valid?
      end
    end
  end

  describe "value types" do
    test "external references need a description, url or external_id" do
      assert_reference_error(
        %{"source_name" => "a"},
        {:any_of, ["description", "url", "external_id"]},
        []
      )

      assert_reference_error(%{"external_id" => "a"}, :required, ["source_name"])

      assert_reference_error(%{"source_name" => "a", "url" => "no url"}, {:expected, :url}, [
        "url"
      ])
    end

    test "hashes accept custom names and check known formats" do
      reference = %{"source_name" => "a", "description" => "b"}
      md5 = String.duplicate("aB", 16)
      json = with_reference(Map.put(reference, "hashes", %{"MD5" => md5, "x_foo_hash" => "z"}))
      assert {:ok, object} = V21.decode(json)
      assert round_trip(object) == json

      for {hashes, path} <- [
            {%{}, []},
            {%{"MD5" => "abc"}, ["MD5"]},
            {%{"SHA-1" => md5}, ["SHA-1"]},
            {%{"SHA-256" => md5}, ["SHA-256"]},
            {%{"SHA3-512" => String.duplicate("g", 128)}, ["SHA3-512"]},
            {%{"ab" => "z"}, ["ab"]},
            {%{"x foo" => "z"}, ["x foo"]},
            {%{"x_foo" => 1}, ["x_foo"]}
          ] do
        path = ["external_references", 0, "hashes" | path]

        assert {:error, %Error{path: ^path}} =
                 V21.decode(with_reference(Map.put(reference, "hashes", hashes)))
      end
    end

    test "kill chain phases need both names" do
      for {json, missing} <- [
            {%{"phase_name" => "a"}, "kill_chain_name"},
            {%{"kill_chain_name" => "a"}, "phase_name"}
          ] do
        object = Map.put(minimal("malware"), "kill_chain_phases", [json])
        assert_error(object, :required, ["kill_chain_phases", 0, missing])
      end
    end

    test "granular markings have either lang or marking_ref, and valid selectors" do
      ref = "marking-definition--#{@uuid}"
      marking = &Map.put(minimal("identity"), "granular_markings", [&1])

      selectors = [
        "name",
        "external_references.[0].source_name",
        "extensions.x-acme-ext.Key",
        "id"
      ]

      assert {:ok, _} = V21.decode(marking.(%{"lang" => "de", "selectors" => selectors}))
      assert {:ok, _} = V21.decode(marking.(%{"marking_ref" => ref, "selectors" => selectors}))

      for invalid <- [%{}, %{"lang" => "de", "marking_ref" => ref}] do
        json = marking.(Map.put(invalid, "selectors", ["name"]))
        assert_error(json, {:only_one_of, ["lang", "marking_ref"]}, ["granular_markings", 0])
      end

      for selector <- ["", "[0]", "labels[0]", "labels.[x]", "labels.", "labels.[-1]"] do
        json = marking.(%{"lang" => "de", "selectors" => ["name", selector]})
        assert_error(json, {:expected, :selector}, ["granular_markings", 0, "selectors", 1])
      end
    end

    test "extensions pass through unchanged under valid keys" do
      extensions = %{
        "extension-definition--#{@uuid}" => %{"extension_type" => "anything", "Rank" => nil},
        "x-acme-ext" => 5
      }

      json = Map.put(minimal("identity"), "extensions", extensions)
      assert {:ok, object} = V21.decode(json)
      assert round_trip(object) == json

      for key <- ["extension-definition--1", "rank", "X-ext"] do
        assert {:error, %Error{path: ["extensions", ^key]}} =
                 V21.decode(Map.put(json, "extensions", %{key => %{}}))
      end
    end

    test "language tags" do
      json = minimal("identity")

      for lang <- ~w(en EN-us zh-Hant-TW de-CH-1996 sl-rozaj-biske es-419 x-private i-klingon) do
        assert {:ok, _} = V21.decode(Map.put(json, "lang", lang))
      end

      for lang <- ["", "e", "en_US", "en-", "english-language-of-sorts", "en-x"] do
        assert_error(Map.put(json, "lang", lang), {:expected, :language}, ["lang"])
      end
    end
  end

  describe "open vocabularies" do
    test "accept every suggested value, and others, which are listed" do
      for {type, name, vocabulary, list?} <- [
            {"identity", "identity_class", "identity-class-ov", false},
            {"identity", "sectors", "industry-sector-ov", true},
            {"indicator", "indicator_types", "indicator-type-ov", true},
            {"indicator", "pattern_type", "pattern-type-ov", false},
            {"malware", "malware_types", "malware-type-ov", true},
            {"malware", "architecture_execution_envs", "processor-architecture-ov", true},
            {"malware", "implementation_languages", "implementation-language-ov", true},
            {"malware", "capabilities", "malware-capabilities-ov", true},
            {"threat-actor", "threat_actor_types", "threat-actor-type-ov", true},
            {"threat-actor", "roles", "threat-actor-role-ov", true},
            {"threat-actor", "sophistication", "threat-actor-sophistication-ov", false},
            {"threat-actor", "resource_level", "attack-resource-level-ov", false},
            {"threat-actor", "primary_motivation", "attack-motivation-ov", false},
            {"threat-actor", "secondary_motivations", "attack-motivation-ov", true},
            {"threat-actor", "personal_motivations", "attack-motivation-ov", true}
          ] do
        terms = &if(list?, do: [&1], else: &1)
        path = if list?, do: [name, 0], else: [name]

        for term <- Vocabulary.values(vocabulary) do
          object = V21.decode!(Map.put(minimal(type), name, terms.(term)))
          assert Vocabulary.non_suggested(object) == []
        end

        object = V21.decode!(Map.put(minimal(type), name, terms.("home-made")))
        assert Vocabulary.non_suggested(object) == [{path, "home-made"}]
      end
    end

    test "custom hash names are listed, also inside bundles" do
      hashes = %{"x_foo" => "z", "MD5" => String.duplicate("a", 32)}
      object = with_reference(%{"source_name" => "a", "description" => "b", "hashes" => hashes})
      bundle = Bundle.new!(objects: [V21.decode!(object)])

      assert Vocabulary.non_suggested(bundle) ==
               [{["objects", 0, "external_references", 0, "hashes"], "x_foo"}]
    end
  end

  describe "bundles and unsupported types" do
    test "objects are optional but not empty" do
      json = %{"type" => "bundle", "id" => "bundle--#{@uuid}"}
      assert {:ok, %Bundle{objects: nil}} = V21.decode(json)
      assert_error(Map.put(json, "objects", []), :empty, ["objects"])
      assert_error(Map.delete(json, "id"), :required, ["id"])
    end

    test "errors locate the object" do
      invalid = Map.delete(minimal("identity"), "name")

      json = %{
        "type" => "bundle",
        "id" => "bundle--#{@uuid}",
        "objects" => [minimal("malware"), invalid]
      }

      assert_error(json, :required, ["objects", 1, "name"])
      assert_raise Error, "objects[1].name: is required", fn -> V21.decode!(json) end
    end

    test "a bundle is not a STIX Object" do
      inner = Bundle.new!([])

      assert {:error, %Error{reason: :not_a_stix_object, path: ["objects", 0]}} =
               Bundle.new(objects: [inner])
    end

    test "unsupported objects keep every property, whatever its name" do
      json = %{
        "type" => "x-acme-thing",
        "id" => "x-acme-thing--#{@uuid}",
        "Odd Name" => nil,
        "id2" => [1]
      }

      assert {:ok, %Unsupported{type: "x-acme-thing"} = object} = V21.decode(json)
      assert round_trip(object) == json
      assert Bundle.new!(objects: [object]).objects == [object]
      assert Unsupported.decode!(object) == object

      assert_error(
        %{json | "id" => "tool--#{@uuid}"},
        {:expected, {:identifier, {:only, ["x-acme-thing"]}}},
        ["id"]
      )
    end
  end

  describe "official examples" do
    for path <- Path.wildcard("test/fixtures/oasis/*.json") do
      test "#{Path.basename(path)} round-trips unchanged" do
        text = File.read!(unquote(path))
        assert {:ok, object} = Stix.decode(text)
        assert round_trip(object) == JSON.decode!(text)
      end
    end

    test "the examples in the specification round-trip unchanged" do
      examples = "test/fixtures/spec-examples.json" |> File.read!() |> JSON.decode!()

      for json <- examples do
        assert {:ok, object} = V21.decode(json)
        refute is_struct(object, Unsupported)
        assert round_trip(object) == json
      end

      types = for {type, _, _} <- @objects, do: type
      assert examples |> Enum.map(& &1["type"]) |> Enum.uniq() |> Enum.sort() == types
    end
  end

  defp minimal(type) do
    {^type, _module, specific} = List.keyfind(@objects, type, 0)

    Map.merge(specific, %{
      "type" => type,
      "spec_version" => "2.1",
      "id" => "#{type}--#{@uuid}",
      "created" => "2016-04-06T20:03:48.000Z",
      "modified" => "2016-04-06T20:03:48.000Z"
    })
  end

  defp with_reference(reference),
    do: Map.put(minimal("identity"), "external_references", [reference])

  defp assert_reference_error(reference, reason, path),
    do: assert_error(with_reference(reference), reason, ["external_references", 0 | path])

  defp assert_error(json, reason, path) do
    assert {:error, %Error{reason: ^reason, path: ^path} = error} = V21.decode(json)
    assert is_binary(Exception.message(error))
  end

  defp round_trip(object), do: object |> Stix.encode!() |> JSON.decode!()
end
