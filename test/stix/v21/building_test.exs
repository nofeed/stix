defmodule Stix.V21.BuildingTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [minimal: 1, round_trip: 1]

  alias Stix.{Error, V21}

  alias Stix.V21.{
    AttackPattern,
    Bundle,
    ExternalReference,
    Identity,
    KillChainPhase,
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
      for name <- ["severity", "username", "phone_number", "action", "defanged"] do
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
end
