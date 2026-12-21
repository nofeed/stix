defmodule Stix.V21.BundleTest do
  use ExUnit.Case, async: true

  import Stix.Examples,
    only: [assert_error: 3, minimal: 1, objects: 0, observables: 0, round_trip: 1]

  doctest Stix.V21
  doctest Stix.V21.Bundle
  doctest Stix.V21.Unsupported

  alias Stix.{Error, V21}
  alias Stix.V21.{Bundle, Identity, Unsupported}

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

  describe "partial decoding" do
    test "leaves out the invalid objects, with the errors of strict decoding" do
      nested = %{"type" => "bundle", "id" => "bundle--#{@uuid}"}
      note = %{"type" => "note", "id" => "note--#{@uuid}"}
      nameless = Map.delete(minimal("identity"), "name")
      objects = [minimal("identity"), nameless, nested, note, 1, minimal("malware")]

      json = %{
        "type" => "bundle",
        "id" => "bundle--#{@uuid}",
        "objects" => objects,
        "x_acme" => 1
      }

      assert {:ok, %{custom: %{"x_acme" => 1}} = bundle, errors} =
               Bundle.decode(json, mode: :partial)

      valid = Enum.map([0, 3, 5], &Enum.at(objects, &1))
      assert bundle == Bundle.decode!(%{json | "objects" => valid})
      assert Enum.map(errors, &elem(&1, 0)) == [1, 2, 4]

      for {index, error} <- errors do
        only = List.duplicate(note, index) ++ [Enum.at(objects, index)]
        assert Bundle.decode(%{json | "objects" => only}) == {:error, error}
      end

      assert round_trip(bundle)["objects"] == valid
    end

    test "gives the same bundle as strict decoding when all is valid" do
      for objects <- [%{}, %{"objects" => [minimal("identity")]}] do
        json = Map.merge(%{"type" => "bundle", "id" => "bundle--#{@uuid}"}, objects)
        bundle = Bundle.decode!(json)
        assert Bundle.decode(json, mode: :partial) == {:ok, bundle, []}
        assert Bundle.decode(bundle, mode: :partial) == {:ok, bundle, []}
      end
    end

    test "takes time in proportion to the size of the bundle" do
      n = 2000
      custom = Map.new(1..n, &{"x_#{&1}", 1})
      objects = List.duplicate(minimal("identity"), n)
      json = %{"type" => "bundle", "id" => "bundle--#{@uuid}", "objects" => objects}

      reductions = fn json ->
        {:reductions, before} = Process.info(self(), :reductions)
        {:ok, _bundle, []} = Bundle.decode(json, mode: :partial)
        {:reductions, later} = Process.info(self(), :reductions)
        later - before
      end

      assert reductions.(Map.merge(json, custom)) < 2 * reductions.(json)
    end

    test "takes a struct" do
      [valid, invalid] = [Identity.new!(name: "A"), %{Identity.new!(name: "A") | name: nil}]
      bundle = Bundle.new!(objects: [valid])

      assert {:ok, ^bundle, [{1, %Error{reason: :required, path: ["objects", 1, "name"]}}]} =
               Bundle.decode(%{bundle | objects: [valid, invalid]}, mode: :partial)
    end

    test "has no objects when none is valid" do
      json = %{"type" => "bundle", "id" => "bundle--#{@uuid}", "objects" => [1]}
      assert {:ok, %Bundle{objects: nil}, [{0, %Error{}}]} = Bundle.decode(json, mode: :partial)
    end

    test "still needs a valid bundle" do
      json = %{"type" => "bundle", "id" => "bundle--#{@uuid}", "objects" => [1]}

      assert Bundle.decode(Map.delete(json, "id"), mode: :partial) ==
               {:error, %Error{reason: :required, path: ["id"]}}

      for invalid <- [
            %{json | "objects" => []},
            %{json | "objects" => [minimal("identity") | 1]},
            %{json | "objects" => 1},
            minimal("identity"),
            1
          ] do
        assert {:error, %Error{}} = error = Bundle.decode(invalid, mode: :partial)
        assert Bundle.decode(invalid) == error
      end
    end
  end

  describe "decoding options" do
    @json %{"type" => "bundle", "id" => "bundle--#{@uuid}", "objects" => [1]}

    test "are strict unless the mode is partial" do
      for json <- [Map.delete(@json, "objects"), @json, minimal("identity"), 1],
          opts <- [[], [mode: :strict]] do
        assert Bundle.decode(json, opts) == Bundle.decode(json)
        text = JSON.encode!(json)
        assert Stix.decode(text, opts) == Stix.decode(text)
        assert {Stix.decode("{", opts), opts} == {Stix.decode("{"), opts}
      end
    end

    test "raise when they are unknown, also if the data is invalid" do
      for decode <- [&Bundle.decode(@json, &1), &Stix.decode("{", &1)] do
        assert_raise ArgumentError, ~r/unknown keys \[:kinds\]/, fn -> decode.(kinds: []) end

        for mode <- [:other, nil, "partial"] do
          message = "expected :mode to be :strict or :partial, got: #{inspect(mode)}"
          assert_raise ArgumentError, message, fn -> decode.(mode: mode) end
        end
      end
    end

    test "raise when they are not a list" do
      for decode <- [&Bundle.decode(@json, &1), &Stix.decode("{", &1)],
          opts <- [%{}, nil, :partial] do
        message = "expected the options to be a keyword list, got: #{inspect(opts)}"
        assert_raise ArgumentError, message, fn -> decode.(opts) end
      end
    end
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
          {:type, :required, {:const, type}, _key} <- module.__properties__(),
          module != Stix.Gadget and not V21.CustomObject.custom?(module),
          do: type

    objects = for {type, _module, _specific} <- objects() ++ observables(), do: type

    assert Enum.sort(types) ==
             Enum.sort(["bundle", "extension-definition", "marking-definition" | objects])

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
