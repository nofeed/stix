defmodule Stix.V21.ExtensionDefinitionTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, round_trip: 1]

  doctest Stix.V21.ExtensionDefinition

  alias Stix.V21
  alias Stix.V21.{ExtensionDefinition, Vocabulary}

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"
  @examples "test/fixtures/spec-extension-definitions.json" |> File.read!() |> JSON.decode!()
  @json hd(@examples)

  test "the examples in the specification round-trip unchanged" do
    assert length(@examples) == 8

    for json <- @examples do
      assert {:ok, %ExtensionDefinition{custom: custom} = definition} = V21.decode(json)
      assert custom == %{}
      assert round_trip(definition) == json
    end
  end

  test "created_by_ref is required" do
    assert_error(Map.delete(@json, "created_by_ref"), :required, ["created_by_ref"])
  end

  test "extension types come from the enumeration" do
    assert_error(
      Map.put(@json, "extension_types", ["new-sdo", "property_extension"]),
      {:expected,
       {:one_of, ~w(new-sdo new-sco new-sro property-extension toplevel-property-extension)}},
      ["extension_types", 1]
    )

    assert_error(Map.put(@json, "extension_types", []), :empty, ["extension_types"])
  end

  test "extension properties need toplevel-property-extension, and are property names" do
    json = Map.put(@json, "extension_properties", ["rank"])

    assert_error(
      json,
      {:only_with, "extension_types", "toplevel-property-extension"},
      ["extension_properties"]
    )

    json = Map.put(json, "extension_types", ["toplevel-property-extension"])
    assert {:ok, _definition} = V21.decode(json)

    assert_error(
      Map.put(json, "extension_properties", ["Rank"]),
      {:expected, :property_name},
      ["extension_properties", 0]
    )
  end

  test "common properties that do not apply are reserved" do
    json = Map.merge(@json, %{"confidence" => 1, "lang" => "en", "extensions" => %{}})
    {:ok, definition} = V21.decode(json)

    assert Vocabulary.non_suggested(definition) == [
             {["custom", "confidence"], "confidence"},
             {["custom", "lang"], "lang"},
             {["custom", "extensions"], "extensions"}
           ]

    assert {:error, _error} =
             ExtensionDefinition.new(
               created_by_ref: @json["created_by_ref"],
               name: "a",
               schema: "a",
               version: "1",
               extension_types: ["new-sdo"],
               custom: %{"lang" => "en"}
             )
  end

  describe "using an extension" do
    @property hd(
                for json <- @examples, json["extension_types"] == ["property-extension"], do: json
              )
    @new_sdo hd(for json <- @examples, json["extension_types"] == ["new-sdo"], do: json)

    defp identity(extensions) do
      Map.put(Stix.Examples.minimal("identity"), "extensions", extensions)
    end

    defp bundle(objects) do
      %{
        "type" => "bundle",
        "id" => "bundle--5d0092c5-5f74-4287-9642-33f4c354e56d",
        "objects" => objects
      }
    end

    test "needs an extension_type of the five kinds, known definition or not" do
      key = @property["id"]

      for {extension, reason, path} <- [
            {%{"rank" => 1}, :required, [key, "extension_type"]},
            {%{"extension_type" => "property_extension"},
             {:expected,
              {:one_of,
               ~w(new-sdo new-sco new-sro property-extension toplevel-property-extension)}},
             [key, "extension_type"]},
            {%{"extension_type" => "new-sdo", 1 => 2}, {:expected, :map_with_string_keys}, [key]},
            {"property-extension", {:expected, :map_with_string_keys}, [key]}
          ] do
        assert_error(identity(%{key => extension}), reason, ["extensions" | path])
      end
    end

    test "has to be of a kind that the known definition lists" do
      key = @property["id"]
      json = identity(%{key => %{"extension_type" => "new-sdo"}})
      definition = V21.decode!(@property)
      reason = {:expected, {:one_of, ["property-extension"]}}
      path = ["extensions", key, "extension_type"]

      # Unknown definition: kept, and listed.
      assert {:ok, identity} = Stix.decode(JSON.encode!(json))
      assert Vocabulary.non_suggested(identity) == [{["extensions", key], key}]

      assert {:error, %{reason: ^reason, path: ^path}} =
               Stix.decode(JSON.encode!(json), extension_definitions: [definition])

      assert {:error, %{reason: ^reason, path: ["objects", 1 | ^path]}} =
               Stix.decode(JSON.encode!(bundle([@property, json])))

      assert {:ok, bundle, [{1, %{reason: ^reason}}]} =
               V21.Bundle.decode(bundle([@property, json, @new_sdo]), mode: :partial)

      assert length(bundle.objects) == 2

      assert Vocabulary.non_suggested(
               V21.decode!(identity(%{key => %{"extension_type" => "property-extension"}})),
               extension_definitions: [definition]
             ) == []
    end

    test "a given definition wins over one in the bundle" do
      key = @property["id"]
      json = identity(%{key => %{"extension_type" => "new-sdo"}})
      broader = V21.decode!(Map.put(@property, "extension_types", ["new-sdo"]))

      assert {:ok, _bundle} =
               V21.Bundle.decode(bundle([@property, json]), extension_definitions: [broader])

      assert {:ok, _bundle} =
               Stix.decode(JSON.encode!(bundle([@property, json])),
                 extension_definitions: [broader]
               )

      assert {:error, _error} = V21.Bundle.decode(bundle([@property, json]))
      assert {:error, _error} = V21.Bundle.new(objects: [@property, json])
    end

    test "the latest version of a definition applies, wherever it is" do
      key = @property["id"]
      json = identity(%{key => %{"extension_type" => "new-sdo"}})

      newer =
        @property
        |> Map.put("extension_types", ["new-sdo"])
        |> Map.put("modified", "2030-01-01T00:00:00.000Z")

      for objects <- [[@property, newer, json], [newer, @property, json]] do
        assert {:ok, _bundle} = V21.Bundle.decode(bundle(objects))
      end

      older =
        V21.decode!(%{
          newer
          | "created" => "2000-01-01T00:00:00.000Z",
            "modified" => "2000-01-01T00:00:00.000Z"
        })

      assert {:error, _error} =
               Stix.decode(JSON.encode!(json),
                 extension_definitions: [V21.decode!(@property), older]
               )

      assert {:ok, _identity} =
               Stix.decode(JSON.encode!(json),
                 extension_definitions: [V21.decode!(newer), V21.decode!(@property)]
               )
    end

    test "custom types are checked too" do
      object = %{
        "type" => "my-favorite-sdo",
        "id" => "my-favorite-sdo--#{@uuid}",
        "spec_version" => "2.1",
        "extensions" => %{@new_sdo["id"] => %{"extension_type" => "property-extension"}}
      }

      assert {:error, %{path: ["objects", 1, "extensions", _key, "extension_type"]}} =
               Stix.decode(JSON.encode!(bundle([@new_sdo, object])))
    end

    test "the published TLP 2.0 extension is always known" do
      marking = V21.MarkingDefinition.tlp("2.0", "amber")
      assert Vocabulary.non_suggested(marking) == []
    end

    test "the published TLP 2.0 extension cannot be redefined" do
      published = V21.MarkingDefinition.tlp_extension_definition()
      json = published |> JSON.encode!() |> JSON.decode!()
      forged = Map.put(json, "extension_types", ["new-sdo"])
      red = V21.MarkingDefinition.tlp("2.0", "red") |> JSON.encode!() |> JSON.decode!()

      assert {:ok, ^published} = V21.decode(json)
      assert {:ok, _definition} = V21.decode(Map.put(json, "x_note", "kept"))

      assert {:error, %{reason: {:expected, {:const, ["property-extension"]}}, path: path}} =
               V21.Bundle.decode(bundle([forged, red]))

      assert path == ["objects", 0, "extension_types"]

      # Partial decoding leaves out the forged definition and keeps the marking.
      red_marking = V21.decode!(red)

      assert {:ok, %{objects: [^red_marking]}, [{0, _error}]} =
               V21.Bundle.decode(bundle([forged, red]), mode: :partial)

      # A definition given with that id, even built by hand, does not apply.
      given = %{published | extension_types: ["new-sdo"]}
      assert {:ok, _marking} = Stix.decode(JSON.encode!(red), extension_definitions: [given])
    end

    test "decoding one object checks its extensions" do
      key = @property["id"]
      json = identity(%{key => %{"extension_type" => "new-sdo"}})
      reason = {:expected, {:one_of, ["property-extension"]}}

      assert {:ok, _identity} = V21.decode(json)

      assert {:error, %{reason: ^reason, path: ["extensions", ^key, "extension_type"]}} =
               V21.decode(json, extension_definitions: [V21.decode!(@property)])

      # The published TLP 2.0 extension is always known.
      tlp = "extension-definition--60a3c5c5-0d10-413e-aab3-9e08dde9e88d"

      assert {:error, %{path: ["extensions", ^tlp, "extension_type"]}} =
               V21.decode(identity(%{tlp => %{"extension_type" => "new-sdo"}}))

      assert_raise ArgumentError, fn -> V21.decode(json, mode: :partial) end
    end

    test "options are checked" do
      for opts <- [[extension_definitions: [%{}]], [extension_definitions: nil], [mode: :partial]] do
        assert_raise ArgumentError, fn ->
          Vocabulary.non_suggested(V21.decode!(@property), opts)
        end
      end

      assert_raise ArgumentError, ~r/:extension_definitions/, fn ->
        Stix.decode("{}", extension_definitions: [@property])
      end
    end
  end
end
