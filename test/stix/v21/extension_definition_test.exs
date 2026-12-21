defmodule Stix.V21.ExtensionDefinitionTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, round_trip: 1]

  doctest Stix.V21.ExtensionDefinition

  alias Stix.V21
  alias Stix.V21.{ExtensionDefinition, Vocabulary}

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
      {:expected, {:one_of, ExtensionDefinition.extension_types()}},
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
end
