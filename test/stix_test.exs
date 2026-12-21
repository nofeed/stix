defmodule StixTest do
  use ExUnit.Case, async: true

  doctest Stix

  alias Stix.{Error, Identifier, Timestamp}
  alias Stix.V21.{Bundle, Identity, Unsupported, Vocabulary}

  @identity_id "identity--f431f809-377b-45e0-aa1c-6a4751cae5ff"

  describe "versioning" do
    setup do
      %{identity: Identity.new!(name: "ACME", custom: %{"x_acme" => nil})}
    end

    test "the first version has equal created and modified", %{identity: identity} do
      assert identity.created == identity.modified
    end

    test "keeps everything but the changes and modified", %{identity: identity} do
      assert {:ok, version} = Stix.new_version(identity, description: "A company")
      assert %{version | description: nil, modified: identity.modified} == identity
      assert Timestamp.compare(version.modified, identity.modified) == :gt
    end

    test "quick successive versions always move forward", %{identity: identity} do
      versions =
        Enum.scan(1..200, identity, fn n, last -> Stix.new_version!(last, name: "v#{n}") end)

      for [a, b] <- Enum.chunk_every([identity | versions], 2, 1, :discard) do
        assert Stix.compare_versions!(a, b) == :lt
      end
    end

    test "moves 1 ms past a modified that is ahead of the clock" do
      identity = Identity.new!(name: "ACME", modified: ~U[2999-12-31 23:59:59.999Z])
      assert to_string(Stix.new_version!(identity, []).modified) == "3000-01-01T00:00:00.000Z"
    end

    test "nil removes a property, unless it is required", %{identity: identity} do
      described = Stix.new_version!(identity, description: "A company")
      assert Stix.new_version!(described, description: nil).description == nil

      assert {:error, %Error{reason: :required, path: ["name"]}} =
               Stix.new_version(identity, name: nil)
    end

    test "an unknown name is an error, also when removing", %{identity: identity} do
      for name <- [:descripton, :x_acme], value <- [nil, "a"] do
        path = [Atom.to_string(name)]

        assert {:error, %Error{reason: :unknown_property, path: ^path}} =
                 Stix.new_version(identity, [{name, value}])
      end

      for value <- [nil, "a"] do
        assert {:error, %Error{reason: {:expected, :atom_keys}, path: []}} =
                 Stix.new_version(identity, %{"description" => value})
      end
    end

    test "a nil modified is generated", %{identity: identity} do
      assert {:ok, version} = Stix.new_version(identity, modified: nil)
      assert Stix.compare_versions!(version, identity) == :gt
    end

    test "is impossible after the last timestamp" do
      identity = Identity.new!(name: "ACME", modified: "9999-12-31T23:59:59.999Z")

      assert {:error, %Error{reason: {:expected, :timestamp}, path: ["modified"]}} =
               Stix.new_version(identity, [])
    end

    test "raises for bundles and unsupported objects" do
      for object <- [
            Bundle.new!([]),
            Unsupported.new!(type: "note", id: Identifier.generate("note"))
          ] do
        assert_raise Protocol.UndefinedError, fn -> Stix.new_version(object, []) end
        assert_raise Protocol.UndefinedError, fn -> Stix.revoke(object) end
        assert_raise Protocol.UndefinedError, fn -> Stix.compare_versions(object, object) end
      end
    end

    test "names the property that cannot change", %{identity: identity} do
      for {name, value} <- [
            type: "malware",
            spec_version: "2.0",
            id: @identity_id,
            created: ~U[2000-01-01 00:00:00.000Z],
            created_by_ref: @identity_id
          ] do
        path = [Atom.to_string(name)]

        assert {:error, %Error{reason: :immutable, path: ^path}} =
                 Stix.new_version(identity, [{name, value}])
      end
    end

    test "accepts an unchanged immutable value in any form, and keeps the original" do
      created = "2016-04-06T20:03:48.000Z"
      identity = Identity.new!(name: "ACME", created: created)

      for same <- [created, "2016-04-06T20:03:48Z", ~U[2016-04-06 20:03:48Z], identity.created] do
        assert {:ok, version} = Stix.new_version(identity, created: same, id: identity.id)
        assert to_string(version.created) == created
      end

      assert {:error, %Error{reason: :immutable}} = Stix.new_version(identity, created: "junk")
    end

    test "an explicit modified must be later", %{identity: identity} do
      assert {:error, %Error{reason: {:after, "modified"}, path: ["modified"]}} =
               Stix.new_version(identity, modified: identity.modified)

      assert {:ok, _} = Stix.new_version(identity, modified: ~U[2999-01-01 00:00:00.000Z])
    end

    test "revoking is final", %{identity: identity} do
      revoked = Stix.revoke!(identity)
      assert revoked.revoked
      assert Stix.compare_versions(revoked, identity) == {:ok, :gt}
      assert {:error, %Error{reason: :revoked}} = Stix.new_version(revoked, revoked: false)
      assert_raise Error, ~r/revoked/, fn -> Stix.revoke!(revoked) end
    end

    test "only versions of one object can be compared", %{identity: identity} do
      other = Identity.new!(name: "Other")
      unsupported = Unsupported.new!(type: "note", id: Identifier.generate("note"))
      assert {:ok, :eq} = Stix.compare_versions(identity, identity)
      assert {:error, %Error{reason: :different_objects}} = Stix.compare_versions(identity, other)

      assert {:error, %Error{reason: :different_objects}} =
               Stix.compare_versions(identity, unsupported)
    end
  end

  describe "JSON errors" do
    test "are returned for invalid JSON and for JSON that is not an object" do
      assert {:error, %Error{reason: {:invalid_json, _}}} = Stix.decode("{")
      assert {:error, %Error{reason: {:expected, :object}}} = Stix.decode("[]")
      assert_raise Error, fn -> Stix.decode!("") end
    end

    test "are returned for text after the JSON value" do
      assert {:error, reason} = JSON.decode("{} x")
      assert {:error, %Error{reason: {:invalid_json, ^reason}}} = Stix.decode("{} x")
    end

    test "are returned for text that partial decoding cannot read" do
      bundle = ~s({"type": "bundle", "id": "bundle--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f", )

      for {json, reason} <- [
            {bundle <> ~s("objects": [{"name": "A", "name": "B"}]}), {:duplicate_key, "name"}},
            {~s({"type": "identity"}), {:expected, {:const, "bundle"}}}
          ] do
        assert {:error, %Error{reason: ^reason}} = Stix.decode(json, mode: :partial)
      end

      assert {:error, %Error{reason: {:invalid_json, _}}} = Stix.decode("{", mode: :partial)
    end

    test "are returned for repeated keys, at any depth" do
      for {json, key} <- [
            {~s({"type": "tool", "type": "malware"}), "type"},
            {~s({"type": "tool", "x": [{"a": {"b": 1, "c": 2, "b": 1}}]}), "b"}
          ] do
        assert {:error, %Error{reason: {:duplicate_key, ^key}} = error} = Stix.decode(json)
        assert Exception.message(error) =~ inspect(key)
      end
    end

    test "are returned for a custom field that is not a map" do
      for custom <- ["x", nil, [x_foo: 1]] do
        identity = %{Identity.new!(name: "ACME") | custom: custom}
        assert {:error, %Error{reason: {:not_encodable, _}}} = Stix.encode(identity)
      end
    end

    test "are returned for values that JSON cannot represent" do
      for value <- [{1}, <<255>>] do
        identity = %{Identity.new!(name: "ACME") | custom: %{"x_acme" => value}}
        assert {:error, %Error{reason: {:not_encodable, _}}} = Stix.encode(identity)
      end
    end
  end

  describe "hostile input" do
    # Each call has to take time and memory in proportion to the size.
    @tag timeout: 60_000
    test "a deeply nested custom property is handled in linear time" do
      depth = 100_000

      # Maps, lists, and maps with a wrong value for a suffix at every level.
      for {open, close, listed} <- [
            {~s({"a":), "}", 0},
            {"[", "]", 0},
            {~s({"a_ref":1,"b":), "}", 1}
          ] do
        deep = String.duplicate(open, depth) <> "1" <> String.duplicate(close, depth)

        json =
          ~s({"type":"identity","spec_version":"2.1","id":"#{@identity_id}",) <>
            ~s("created":"2016-04-06T20:03:00.000Z","modified":"2016-04-06T20:03:00.000Z",) <>
            ~s("name":"ACME","x_deep":#{deep}})

        {decode, {:ok, identity}} = :timer.tc(fn -> Stix.decode(json) end)
        {listing, terms} = :timer.tc(fn -> Vocabulary.non_suggested(identity) end)

        {building, _result} =
          :timer.tc(fn -> Identity.new(name: "ACME", custom: identity.custom) end)

        assert length(terms) == listed
        for microseconds <- [decode, listing, building], do: assert(microseconds < 1_000_000)
      end
    end
  end
end
