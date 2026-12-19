defmodule Stix.V21.ObjectsTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, minimal: 1, objects: 0, round_trip: 1]

  doctest Stix.V21.AttackPattern
  doctest Stix.V21.Campaign
  doctest Stix.V21.Identity
  doctest Stix.V21.Indicator
  doctest Stix.V21.IntrusionSet
  doctest Stix.V21.Malware
  doctest Stix.V21.Relationship
  doctest Stix.V21.Report
  doctest Stix.V21.Sighting
  doctest Stix.V21.ThreatActor
  doctest Stix.V21.Tool
  doctest Stix.V21.Vulnerability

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
              {"id", "note--#{@uuid}"},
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

      test "keeps reserved names when decoding, and rejects them when building" do
        for name <- ~w(defanged severity username phone_number action) do
          assert {:ok, object} = V21.decode(Map.put(minimal(unquote(type)), name, true))
          assert V21.Vocabulary.non_suggested(object) == [{["custom", name], name}]

          assert unquote(module).new(Map.from_struct(object)) ==
                   {:error, %Error{reason: :reserved, path: ["custom", name]}}
        end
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
      for type <- ["campaign", "intrusion-set", "malware", "sighting", "threat-actor"] do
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

    test "have the properties that the specification lists" do
      common =
        ~w(type spec_version id created_by_ref created modified revoked labels confidence lang
           external_references object_marking_refs granular_markings extensions)

      for {type, specific} <- [
            {"campaign", ~w(name description aliases first_seen last_seen objective)},
            {"intrusion-set",
             ~w(name description aliases first_seen last_seen goals resource_level
                primary_motivation secondary_motivations)},
            {"report", ~w(name description report_types published object_refs)},
            {"tool", ~w(name description tool_types aliases kill_chain_phases tool_version)},
            {"vulnerability", ~w(name description)}
          ] do
        %module{} = V21.decode!(minimal(type))
        names = for {name, _, _} <- module.__properties__(), do: Atom.to_string(name)
        assert Enum.sort(names) == Enum.sort(common ++ specific)
      end
    end

    test "tool: tool_version is not a vocabulary" do
      tool = V21.decode!(Map.put(minimal("tool"), "tool_version", "1.0"))
      assert V21.Vocabulary.non_suggested(tool) == []
    end

    test "report: object_refs can have any type but bundle" do
      refs = for type <- ~w(file marking-definition sighting x-acme), do: "#{type}--#{@uuid}"
      json = Map.put(minimal("report"), "object_refs", refs)
      assert {:ok, %{object_refs: ^refs}} = V21.decode(json)

      assert {:error, %Error{path: ["object_refs", 0]}} =
               V21.decode(Map.put(json, "object_refs", ["bundle--#{@uuid}"]))

      assert_error(Map.put(json, "object_refs", []), :empty, ["object_refs"])
    end

    test "vulnerability: CVE references" do
      for {source, id, valid?} <- [
            {"cve", "CVE-2014-0160", true},
            {"cve", "CVE-2021-1234567", true},
            {"cve", "2014-0160", false},
            {"cve", "CVE-2014-160", false},
            {"cve", "cve-2014-0160", false},
            {"cve", "xCVE-2014-0160", false},
            {"cve", "CVE-2014-0160x", false},
            {"cve", nil, false},
            {"other", "2014-0160", true}
          ] do
        reference = %{"source_name" => source, "description" => "a", "external_id" => id}
        valid = %{"source_name" => "cve", "external_id" => "CVE-2014-0160"}
        references = [valid, Map.reject(reference, fn {_name, value} -> value == nil end)]
        json = Map.put(minimal("vulnerability"), "external_references", references)

        if valid?,
          do: assert({:ok, _} = V21.decode(json)),
          else:
            assert_error(json, {:expected, :cve_id}, ["external_references", 1, "external_id"])
      end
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
