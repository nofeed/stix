defmodule Stix.ErrorTest do
  use ExUnit.Case, async: true

  doctest Stix.Error

  alias Stix.Error

  test "errors read as sentences, after the path" do
    for {reason, message} <- [
          {:unknown_property, "is not a property of this object"},
          {:standard_property, "is a standard property and cannot be custom"},
          {:reserved, "is reserved by STIX and cannot be used"},
          {:immutable, "cannot change between versions"},
          {:different_objects, "objects do not share the same id"},
          {:not_a_stix_object, "is not a STIX Object"},
          {:circular, "refers to the marking definition that it is in"},
          {:selects_nothing, "does not select any content of the object"},
          {:not_in_published_tlp, "is not in the published TLP definition"},
          {:invalid_pattern, "is not valid in a STIX pattern"},
          {:unsupported_value, "is not a value that a cyber-observable can be built from"},
          {{:unsupported, :until_1_0}, "is not supported until version 1.0"}
        ] do
      assert Exception.message(%Error{reason: reason}) == message

      assert Exception.message(%Error{reason: reason, path: ["a", 0, "b"]}) ==
               "a[0].b: " <> message

      assert Exception.message(%Error{reason: reason, position: 7}) == "at byte 7: " <> message
    end
  end

  test "every expectation reads as a phrase" do
    {:ok, types} = Code.Typespec.fetch_types(Error)
    {:type, _, :union, members} = for({:type, {:expected, t, []}} <- types, do: t) |> hd()
    atoms = for {:atom, _, name} <- members, do: name
    assert length(atoms) == 30

    for name <- atoms do
      message = Exception.message(%Error{reason: {:expected, name}})
      assert "expected " <> phrase = message
      refute phrase =~ inspect(name)
    end

    for {expected, phrase} <- [
          {{:const, "2.1"}, ~s("2.1")},
          {{:const, %Stix.Timestamp{seconds: "2017-01-20T00:00:00"}}, ~s("2017-01-20T00:00:00Z")},
          {{:const, %{"tlp" => "red"}}, ~s({"tlp":"red"})},
          {{:integer, 0..100}, "an integer from 0 to 100"},
          {{:any, [:string, {:integer, 0..1}]}, "a string or an integer from 0 to 1"},
          {{:identifier, {:only, ["file", "artifact"]}},
           "an identifier of type file or artifact"},
          {{:identifier, {:except, []}}, "an identifier"},
          {{:identifier, {:except, ["bundle"]}}, "an identifier of a type other than bundle"}
        ] do
      assert Exception.message(%Error{reason: {:expected, expected}, path: ["a"]}) ==
               "a: expected " <> phrase
    end
  end
end
