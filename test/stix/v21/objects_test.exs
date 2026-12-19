defmodule Stix.V21.ObjectsTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, minimal: 1, objects: 0, round_trip: 1]

  doctest Stix.V21.AttackPattern
  doctest Stix.V21.Identity
  doctest Stix.V21.Indicator
  doctest Stix.V21.Malware
  doctest Stix.V21.Relationship
  doctest Stix.V21.Sighting
  doctest Stix.V21.ThreatActor

  alias Stix.{Error, V21}

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"
  @common ~w(type spec_version id created modified)

  for {type, module, specific} <- objects() do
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
end
