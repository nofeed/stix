defmodule Stix.V21.BundleTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, minimal: 1, objects: 0, round_trip: 1]

  doctest Stix.V21
  doctest Stix.V21.Bundle
  doctest Stix.V21.Unsupported

  alias Stix.{Error, V21}
  alias Stix.V21.{Bundle, Unsupported}

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"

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

  test "no type with its own module decodes as unsupported" do
    {:ok, modules} = :application.get_key(:stix, :modules)

    types =
      for module <- modules,
          Code.ensure_loaded?(module) and function_exported?(module, :__properties__, 0),
          {:type, :required, {:const, type}} <- module.__properties__(),
          module != Stix.Gadget,
          do: type

    objects = for {type, _module, _specific} <- objects(), do: type
    assert Enum.sort(types) == Enum.sort(["bundle", "marking-definition" | objects])

    for type <- types do
      json = %{"type" => type, "id" => "#{type}--#{@uuid}"}
      refute match?({:ok, %Unsupported{}}, V21.decode(json))
    end
  end

  test "unsupported objects cannot have a type with its own module" do
    expected = {:error, %Error{reason: {:expected, :unsupported_type}, path: ["type"]}}

    for type <- ["indicator", "identity", "bundle"] do
      assert Unsupported.new(type: type, id: "#{type}--#{@uuid}") == expected
    end

    assert Unsupported.decode(minimal("identity")) == expected
    assert minimal("identity") |> V21.decode!() |> Unsupported.decode() == expected
  end
end
