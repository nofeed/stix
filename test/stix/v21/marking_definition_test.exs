defmodule Stix.V21.MarkingDefinitionTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, minimal: 1, round_trip: 1]

  doctest Stix.V21.MarkingDefinition

  alias Stix.{Error, V21}
  alias Stix.V21.{Bundle, Identity, MarkingDefinition, Vocabulary}

  @id "marking-definition--4a0042fe-8b88-40fe-9600-dfa128ce6fbd"
  @tlp_2 "extension-definition--60a3c5c5-0d10-413e-aab3-9e08dde9e88d"
  @levels [
    {"1.0", ~w(white green amber red)},
    {"2.0", ~w(clear green amber amber+strict red)}
  ]

  describe "TLP" do
    test "tlp/2 returns the published objects" do
      published =
        for(
          level <- ~w(clear green amber amber+strict red),
          do: hd(read("oasis-common/tlp-#{level}.json")["objects"])
        ) ++ Enum.filter(read("spec-markings.json"), &(&1["definition_type"] == "tlp"))

      markings = for {version, levels} <- @levels, level <- levels, do: {version, level}
      assert length(published) == length(markings)

      for {version, level} <- markings do
        marking = MarkingDefinition.tlp(version, level)
        json = round_trip(marking)
        assert json in published
        assert V21.decode(json) == {:ok, marking}
        assert Vocabulary.non_suggested(marking) == []
      end
    end

    test "tlp_level/1 reads the version and level of each published id" do
      for {version, levels} <- @levels, level <- levels do
        assert MarkingDefinition.tlp_level(MarkingDefinition.tlp(version, level).id) ==
                 {version, level}
      end

      amber_strict = MarkingDefinition.tlp("2.0", "amber+strict").id

      for other <- [@id, String.upcase(amber_strict), nil, 1, String.to_atom(amber_strict)] do
        assert MarkingDefinition.tlp_level(other) == nil
      end
    end

    test "strictest_tlp/1 orders the levels, with TLP 1.0 white as clear" do
      id = &MarkingDefinition.tlp(&1, &2).id
      order = ~w(clear green amber amber+strict red)

      for {version, levels} <- @levels, level <- levels do
        expected = if level == "white", do: "clear", else: level
        assert MarkingDefinition.strictest_tlp([id.(version, level)]) == expected
      end

      for {version, levels} <- @levels,
          {level, rank} <- Enum.with_index(order),
          {other, other_rank} <- Enum.with_index(order),
          level in levels or (version == "1.0" and level == "clear") do
        mine = id.(version, if(level == "clear" and version == "1.0", do: "white", else: level))
        refs = [@id, mine, id.("2.0", other), nil]
        expected = Enum.at(order, max(rank, other_rank))
        assert MarkingDefinition.strictest_tlp(refs) == expected
        assert MarkingDefinition.strictest_tlp(Enum.reverse(refs)) == expected
      end

      assert MarkingDefinition.strictest_tlp([id.("1.0", "amber"), id.("2.0", "green")]) ==
               "amber"

      assert MarkingDefinition.strictest_tlp([]) == nil
      assert MarkingDefinition.strictest_tlp([@id, 1, String.upcase(id.("2.0", "red"))]) == nil
    end

    test "tlp/2 raises for other levels" do
      for {version, level} <- [{"1.0", "clear"}, {"2.0", "white"}, {"2.0", "GREEN"}] do
        assert_raise KeyError, fn -> MarkingDefinition.tlp(version, level) end
      end
    end

    test "cannot be made or changed" do
      for {version, levels} <- @levels, level <- levels do
        json = round_trip(MarkingDefinition.tlp(version, level))

        for {name, value} <- [
              {"id", @id},
              {"created", "2020-01-01T00:00:00.000Z"},
              {"name", "TLP:OTHER"}
            ] do
          expected =
            {:expected, {:const, MarkingDefinition.tlp(version, level) |> Map.get(atom(name))}}

          assert_error(Map.put(json, name, value), expected, [name])
        end

        assert {:error, %Error{path: ["name"]}} =
                 MarkingDefinition.new(%{Map.from_struct(V21.decode!(json)) | name: nil})
      end

      assert {:error, %Error{path: ["id"]}} =
               MarkingDefinition.new(
                 name: "TLP:RED",
                 definition_type: "tlp",
                 definition: %{"tlp" => "red"}
               )
    end

    test "1.0 without a name is decoded and listed, as it comes from STIX 2.0" do
      for level <- ~w(white green amber red) do
        marking = MarkingDefinition.tlp("1.0", level)
        json = marking |> round_trip() |> Map.delete("name")
        assert {:ok, %{name: nil} = nameless} = V21.decode(json)
        assert round_trip(nameless) == json
        assert Vocabulary.non_suggested(nameless) == [{["name"], marking.name}]

        assert Vocabulary.non_suggested(Bundle.new!(objects: [nameless])) ==
                 [{["objects", 0, "name"], marking.name}]

        expected = %Error{reason: {:expected, {:const, marking.name}}, path: ["name"]}
        assert MarkingDefinition.new(Map.from_struct(nameless)) == {:error, expected}
        assert V21.decode(Map.put(json, "name", "TLP")) == {:error, expected}

        for {key, value} <- [{"created", "2017-01-21T00:00:00.000Z"}, {"id", @id}] do
          assert {:error, %Error{path: [^key]}} = V21.decode(Map.put(json, key, value))
        end

        # Its id alone claims the level.
        untyped = Map.merge(json, %{"definition_type" => "x", "definition" => %{"x" => 1}})
        assert {:error, %Error{reason: {:expected, {:const, _}}}} = V21.decode(untyped)
      end
    end

    test "2.0 needs its name" do
      json = "2.0" |> MarkingDefinition.tlp("red") |> round_trip() |> Map.delete("name")
      assert_error(json, {:expected, {:const, "TLP:RED"}}, ["name"])
    end

    test "cannot have more standard properties, such as a second level" do
      tlp_2 = %{@tlp_2 => %{"extension_type" => "property-extension", "tlp_2_0" => "red"}}
      statement = %{"statement" => "share freely"}
      reference = %{"source_name" => "a", "description" => "b"}
      marking_ref = MarkingDefinition.tlp("1.0", "white").id

      for {version, level, name, value} <- [
            {"1.0", "green", "extensions", tlp_2},
            {"2.0", "red", "definition_type", "statement"},
            {"2.0", "red", "definition", statement},
            {"2.0", "red", "created_by_ref", Stix.Identifier.generate("identity")},
            {"2.0", "red", "external_references", [reference]},
            {"1.0", "red", "object_marking_refs", [marking_ref]}
          ] do
        json = Map.put(round_trip(MarkingDefinition.tlp(version, level)), name, value)
        assert_error(json, :not_in_published_tlp, [name])
      end

      json = round_trip(MarkingDefinition.tlp("2.0", "red"))
      both = Map.put(json, "definition", %{"tlp" => "white"})
      assert {:error, %Error{reason: {:expected, {:const, _published}}}} = V21.decode(both)

      untyped = %{"definition" => %{"tlp" => "red"}, "extensions" => %{"x-acme-ext" => 1}}
      json = Map.merge(Map.drop(json, ["name"]), Map.put(untyped, "id", @id))
      assert {:error, %Error{reason: {:expected, {:const, _published}}}} = V21.decode(json)
    end

    test "has only the published levels" do
      json = round_trip(MarkingDefinition.tlp("1.0", "red"))

      for definition <- [%{"tlp" => "clear"}, %{"tlp" => 1}, %{"x" => 1}] do
        assert {:error, %Error{reason: {:expected, {:one_of, levels}}, path: path} = error} =
                 V21.decode(Map.put(json, "definition", definition))

        assert path == ["definition", "tlp"]
        assert Enum.sort(levels) == ~w(amber green red white)
        assert Exception.message(error) =~ " or "
      end

      json = round_trip(MarkingDefinition.tlp("2.0", "red"))

      for extension <- [%{"tlp_2_0" => "white"}, %{}] do
        extension = Map.put(extension, "extension_type", "property-extension")

        assert {:error, %Error{path: ["extensions", @tlp_2, "tlp_2_0"]}} =
                 V21.decode(Map.put(json, "extensions", %{@tlp_2 => extension}))
      end

      # Extensions with a definition are objects with an extension_type.
      assert {:error, %Error{path: ["extensions", @tlp_2]}} =
               V21.decode(Map.put(json, "extensions", %{@tlp_2 => "red"}))

      assert {:error, %Error{path: ["extensions", @tlp_2]}} =
               MarkingDefinition.new(extensions: %{@tlp_2 => ~D[2020-01-01]})
    end

    test "a published id needs the published content" do
      red = MarkingDefinition.tlp("1.0", "red")

      assert {:error, %Error{reason: {:expected, {:const, _published}}}} =
               MarkingDefinition.new(
                 id: red.id,
                 created: red.created,
                 definition_type: "statement",
                 definition: %{"statement" => "a"}
               )
    end

    test "accepts an equal timestamp, and custom properties" do
      json =
        MarkingDefinition.tlp("2.0", "green")
        |> round_trip()
        |> Map.merge(%{"created" => "2022-10-01T00:00:00.000000Z", "x_acme" => 1})

      assert {:ok, marking} = V21.decode(json)
      assert round_trip(marking) == json
    end
  end

  describe "marking definitions" do
    test "need a definition with its type, or extensions" do
      base = %{
        "type" => "marking-definition",
        "spec_version" => "2.1",
        "id" => @id,
        "created" => "2016-08-01T00:00:00.000Z"
      }

      assert_error(base, :required, ["definition_type"])
      typed = Map.put(base, "definition_type", "statement")
      assert_error(Map.put(base, "definition_type", "x-acme"), :required, ["definition"])
      assert_error(typed, :required, ["definition"])
      path = ["definition", "statement"]
      incomplete = Map.put(typed, "definition", %{"a" => 1})
      assert_error(incomplete, :required, path)
      assert_error(Map.put(incomplete, "extensions", %{"x-acme-ext" => 1}), :required, path)
      invalid = Map.put(typed, "definition", %{"statement" => 1})
      assert_error(invalid, {:expected, :string}, path)
      assert_error(Map.put(typed, "definition", %{}), :empty, ["definition"])
      not_a_map = Map.put(typed, "definition", "a")
      assert_error(not_a_map, {:expected, :map_with_string_keys}, ["definition"])

      for valid <- [
            Map.put(base, "extensions", %{"x-acme-ext" => 1}),
            Map.put(typed, "extensions", %{"x-acme-ext" => 1}),
            Map.merge(base, %{"definition_type" => "x-acme", "definition" => %{"a" => 1}}),
            Map.put(typed, "definition", %{"statement" => "a"})
          ] do
        assert {:ok, marking} = V21.decode(valid)
        assert round_trip(marking) == valid

        assert Vocabulary.non_suggested(marking) ==
                 if(valid["definition_type"] == "x-acme",
                   do: [{["definition_type"], "x-acme"}],
                   else: []
                 )

        for name <- Map.keys(base), do: assert_error(Map.delete(valid, name), :required, [name])
      end
    end

    test "do not have the properties that depend on versions or language" do
      statement = statement()

      for {name, value} <- [
            {"modified", "2016-08-01T00:00:00.000Z"},
            {"revoked", true},
            {"labels", ["a"]},
            {"confidence", 1},
            {"lang", "en"},
            {"defanged", false},
            {"severity", 1}
          ] do
        json = Map.put(round_trip(statement), name, value)
        assert {:ok, marking} = V21.decode(json)
        assert round_trip(marking) == json
        assert Vocabulary.non_suggested(marking) == [{["custom", name], name}]

        assert {:error, %Error{reason: :reserved}} =
                 MarkingDefinition.new(%{Map.from_struct(statement) | custom: %{name => value}})
      end
    end

    test "have their own properties" do
      names = for {_, _, _, key} <- MarkingDefinition.__properties__(), do: key

      assert Enum.sort(names) ==
               ~w(created created_by_ref definition definition_type extensions external_references
                  granular_markings id name object_marking_refs spec_version type)
    end

    test "are created now" do
      created = Stix.Timestamp.to_datetime(statement().created)
      assert DateTime.diff(DateTime.utc_now(), created) in 0..5
    end

    test "cannot be versioned" do
      marking = statement()
      assert_raise Protocol.UndefinedError, fn -> Stix.new_version(marking, name: "a") end
      assert_raise Protocol.UndefinedError, fn -> Stix.compare_versions(marking, marking) end
    end

    test "can be marked, but not by themselves" do
      attributes = Map.from_struct(%{statement() | id: @id})
      red = MarkingDefinition.tlp("2.0", "red").id

      assert {:ok, _} = MarkingDefinition.new(%{attributes | object_marking_refs: [red]})

      assert MarkingDefinition.new(%{attributes | object_marking_refs: [red, @id]}) ==
               {:error, %Error{reason: :circular, path: ["object_marking_refs", 1]}}

      granular =
        for ref <- [red, @id], do: %{"marking_ref" => ref, "selectors" => ["definition"]}

      assert MarkingDefinition.new(%{attributes | granular_markings: granular}) ==
               {:error, %Error{reason: :circular, path: ["granular_markings", 1, "marking_ref"]}}
    end

    test "can be in a bundle" do
      assert {:ok, bundle} =
               Bundle.new(objects: [statement(), MarkingDefinition.tlp("2.0", "red")])

      assert {:ok, ^bundle} = bundle |> Stix.encode!() |> Stix.decode()
    end
  end

  describe "granular markings" do
    # The object and the selectors are those of section 7.2.3.1.
    @heartbleed %{
      "id" => "vulnerability--ee916c28-c7a4-4d0d-ad56-a8d357f89fef",
      "spec_version" => "2.1",
      "created" => "2016-02-14T00:00:00.000Z",
      "modified" => "2016-02-14T00:00:00.000Z",
      "type" => "vulnerability",
      "name" => "CVE-2014-0160",
      "description" => "The (1) TLS...",
      "external_references" => [%{"source_name" => "cve", "external_id" => "CVE-2014-0160"}],
      "labels" => ["heartbleed", "has-logo"],
      "x_acme" => %{"a" => [nil]}
    }

    test "select content of the object" do
      for selector <- [
            "description",
            "external_references.[0].source_name",
            "labels.[0]",
            "labels",
            "external_references",
            "id",
            "created",
            "x_acme.a.[0]",
            "granular_markings.[0].selectors"
          ] do
        assert {:ok, object} = V21.decode(marked([selector]))
        assert round_trip(object) == marked([selector])
      end
    end

    test "cannot select what the object does not have" do
      for selector <- [
            "pattern",
            "external_references.[3]",
            "description.[0]",
            "labels.name",
            "labels.[2]",
            "revoked",
            "created.seconds",
            "external_references.[0].url",
            "external_references.[0].custom",
            "custom",
            "custom.x_acme",
            "x_acme.b"
          ] do
        path = ["granular_markings", 0, "selectors", 1]
        assert_error(marked(["name", selector]), :selects_nothing, path)
      end
    end

    test "use the JSON of Elixir values in a struct that is decoded again" do
      decode = fn value, selector ->
        marking = %{"lang" => "en", "selectors" => [selector]}
        identity = Identity.new!(name: "A")
        V21.decode(%{identity | custom: %{"x_acme" => value}, granular_markings: [marking]})
      end

      assert {:ok, identity} = decode.(%{rank: 1}, "x_acme.rank")
      assert round_trip(identity)["x_acme"] == %{"rank" => 1}

      assert {:error, %Error{reason: :selects_nothing}} =
               decode.(~U[2020-01-01 00:00:00Z], "x_acme.year")

      assert decode.([1 | 2], "x_acme.[1]") ==
               {:error, %Error{reason: {:expected, :json_value}, path: ["custom", "x_acme"]}}
    end

    test "are checked on objects of other types" do
      json = %{"type" => "note", "id" => "note--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"}
      marked = &Map.merge(json, %{"content" => "a", "granular_markings" => &1})
      marking = &%{"lang" => "en", "selectors" => [&1]}

      valid = marked.([marking.("content"), marking.("id")])
      assert {:ok, %V21.Unsupported{} = object} = V21.decode(valid)
      assert round_trip(object) == valid

      path = ["granular_markings", 0, "selectors", 0]
      assert_error(marked.([marking.("name")]), :selects_nothing, path)
      assert_error(marked.([marking.("")]), {:expected, :selector}, path)
      assert_error(marked.(1), {:expected, :list}, ["granular_markings"])

      assert {:error, %Error{reason: :selects_nothing, path: ^path}} =
               V21.Unsupported.new(
                 type: "note",
                 id: json["id"],
                 custom: %{"granular_markings" => [marking.("name")]}
               )
    end

    test "can have an index of several digits" do
      json = Map.put(marked(["labels.[100]"]), "labels", labels(101))
      assert {:ok, _} = V21.decode(json)
    end

    test "have indexes of at most nine digits" do
      path = ["granular_markings", 0, "selectors", 0]
      assert_error(marked(["labels.[999999999]"]), :selects_nothing, path)
      assert_error(marked(["labels.[1000000000]"]), {:expected, :selector}, path)
    end

    test "do not take an index for the name of a property" do
      json = Map.put(marked(["x_acme.[0]"]), "x_acme", %{"[0]" => "a"})
      assert_error(json, :selects_nothing, ["granular_markings", 0, "selectors", 0])
    end

    test "are checked in linear time" do
      reductions = fn n ->
        json = Map.put(marked(List.duplicate("labels.[#{n - 1}]", n)), "labels", labels(n))
        {:reductions, before} = Process.info(self(), :reductions)
        {:ok, _} = V21.decode(json)
        {:reductions, later} = Process.info(self(), :reductions)
        later - before
      end

      assert reductions.(4_000) < 6 * reductions.(1_000)
    end

    test "with a huge index are an error" do
      selector = "labels.[#{String.duplicate("9", 2_000_000)}]"
      path = ["granular_markings", 0, "selectors", 0]
      assert_error(marked([selector]), {:expected, :selector}, path)
    end

    test "are checked when building and versioning, and on marking definitions" do
      marking = &[%{"lang" => "de", "selectors" => [&1]}]

      assert {:error, %Error{reason: :selects_nothing}} =
               Identity.new(name: "A", granular_markings: marking.("description"))

      identity =
        Identity.new!(name: "A", description: "B", granular_markings: marking.("description"))

      assert {:error, %Error{reason: :selects_nothing}} =
               Stix.new_version(identity, description: nil)

      assert {:ok, _} = Stix.new_version(identity, description: nil, granular_markings: nil)

      attributes = Map.from_struct(statement())
      valid = %{attributes | granular_markings: marking.("definition.statement")}
      assert {:ok, _} = MarkingDefinition.new(valid)

      assert {:error, %Error{reason: :selects_nothing}} =
               MarkingDefinition.new(%{attributes | granular_markings: marking.("name")})
    end

    test "locate the first selector that fails" do
      markings = [
        %{"lang" => "de", "selectors" => ["name"]},
        %{"lang" => "fr", "selectors" => ["nothing", "name"]}
      ]

      json = Map.put(minimal("identity"), "granular_markings", markings)
      assert_error(json, :selects_nothing, ["granular_markings", 1, "selectors", 0])
    end

    defp labels(n), do: List.duplicate("a", n)

    defp marked(selectors),
      do: Map.put(@heartbleed, "granular_markings", [%{"lang" => "en", "selectors" => selectors}])
  end

  defp statement do
    MarkingDefinition.new!(
      definition_type: "statement",
      definition: %{"statement" => "Copyright 2019, Example Corp"}
    )
  end

  defp atom(name), do: String.to_existing_atom(name)
  defp read(path), do: "test/fixtures/#{path}" |> File.read!() |> JSON.decode!()
end
