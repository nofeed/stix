defmodule StixTest do
  use ExUnit.Case, async: true

  doctest Stix
  doctest Stix.Error
  doctest Stix.Identifier
  doctest Stix.Timestamp

  alias Stix.{Error, Identifier, Timestamp}
  alias Stix.V21.{Identity, Unsupported}

  @identity_id "identity--f431f809-377b-45e0-aa1c-6a4751cae5ff"

  describe "identifiers" do
    test "generates unique version 4 UUIDs" do
      ids = for _ <- 1..100, do: Identifier.generate("malware")
      assert ids == Enum.uniq(ids)

      for id <- ids do
        assert id =~
                 ~r/\Amalware--[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/

        assert Identifier.type(id) == {:ok, "malware"}
      end
    end

    test "accepts UUID versions 1 to 5 and no others" do
      for version <- 1..5 do
        assert {:ok, "file"} =
                 Identifier.type("file--28bb3599-77cd-#{version}a82-a950-b5bc3caf07c4")
      end

      for version <- [0, 6, 7] do
        assert :error = Identifier.type("file--28bb3599-77cd-#{version}a82-a950-b5bc3caf07c4")
      end
    end

    test "rejects malformed identifiers" do
      uuid = "f431f809-377b-45e0-aa1c-6a4751cae5ff"

      for id <- [
            uuid,
            "--" <> uuid,
            "identity-" <> uuid,
            "identity---" <> uuid,
            "Identity--" <> uuid,
            "ab--" <> uuid,
            "x--y--" <> uuid,
            "identity--" <> String.replace(uuid, "f431", "g431"),
            "identity--" <> String.replace(uuid, "-aa1c-", "-ca1c-"),
            "identity--" <> uuid <> "\n",
            "",
            nil,
            7
          ] do
        assert Identifier.type(id) == :error, "accepted #{inspect(id)}"
      end
    end
  end

  describe "timestamps" do
    test "keep their exact text" do
      for text <- [
            "2016-01-20T12:31:12Z",
            "2016-01-20T12:31:12.0Z",
            "2016-01-20T12:31:12.120Z",
            "2016-01-20T12:31:12.123456789012Z",
            "2016-12-31T23:59:60Z"
          ] do
        assert {:ok, timestamp} = Timestamp.parse(text)
        assert to_string(timestamp) == text
        assert JSON.encode!(timestamp) == ~s("#{text}")
      end
    end

    test "reject everything that is not RFC 3339 in UTC with Z" do
      for text <- [
            "2016-01-20T12:31:12.Z",
            "2016-01-20T12:31:12",
            "2016-01-20T12:31:12+00:00",
            "2016-01-20t12:31:12z",
            "2016-01-20 12:31:12Z",
            "2016-02-30T12:31:12Z",
            "2016-01-20T24:00:00Z",
            "2016-01-20T12:31:60Z",
            "2016-01-20T12:31Z",
            "2016-01-20T12:31:12Z\n",
            "2016-01-20",
            nil,
            1
          ] do
        assert {:error, %Error{reason: {:expected, :timestamp}}} = Timestamp.parse(text)
      end
    end

    test "compare at full precision" do
      ordered =
        ~w(2016-01-20T12:31:12Z 2016-01-20T12:31:12.09Z 2016-01-20T12:31:12.1Z
           2016-01-20T12:31:12.1000000001Z 2016-01-20T12:31:13Z 2016-12-31T23:59:59.9Z
           2016-12-31T23:59:60Z 2017-01-01T00:00:00Z)
        |> Enum.map(fn text -> text |> Timestamp.parse() |> Error.unwrap!() end)

      for {a, i} <- Enum.with_index(ordered), {b, j} <- Enum.with_index(ordered) do
        expected = if i < j, do: :lt, else: if(i == j, do: :eq, else: :gt)
        assert Timestamp.compare(a, b) == expected
      end
    end

    test "convert from other time zones' UTC instant" do
      zoned = %{
        ~U[2016-01-20 13:00:00.000Z]
        | time_zone: "Europe/Madrid",
          utc_offset: 3600,
          zone_abbr: "CET"
      }

      assert {:ok, timestamp} = Timestamp.from_datetime(zoned)
      assert to_string(timestamp) == "2016-01-20T12:00:00.000Z"
    end
  end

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
      unsupported = Unsupported.new!(type: "tool", id: Identifier.generate("tool"))
      assert {:ok, :eq} = Stix.compare_versions(identity, identity)
      assert {:error, %Error{reason: :different_objects}} = Stix.compare_versions(identity, other)

      assert {:error, %Error{reason: :different_objects}} =
               Stix.compare_versions(identity, unsupported)
    end
  end

  test "errors read as sentences, after the path" do
    for {reason, message} <- [
          {:unknown_property, "is not a property of this object"},
          {:standard_property, "is a standard property and cannot be custom"},
          {:reserved, "is reserved by STIX and cannot be used"},
          {:immutable, "cannot change between versions"},
          {:different_objects, "objects do not share the same id"},
          {:not_a_stix_object, "is not a STIX Object"}
        ] do
      assert Exception.message(%Error{reason: reason}) == message

      assert Exception.message(%Error{reason: reason, path: ["a", 0, "b"]}) ==
               "a[0].b: " <> message
    end
  end

  describe "JSON errors" do
    test "are returned for invalid JSON and for JSON that is not an object" do
      assert {:error, %Error{reason: {:invalid_json, _}}} = Stix.decode("{")
      assert {:error, %Error{reason: {:expected, :object}}} = Stix.decode("[]")
      assert_raise Error, fn -> Stix.decode!("") end
    end

    test "are returned for values that JSON cannot represent" do
      for value <- [{1}, <<255>>] do
        identity = Identity.new!(name: "ACME", custom: %{"x_acme" => value})
        assert {:error, %Error{reason: {:not_encodable, _}}} = Stix.encode(identity)
      end
    end
  end
end
