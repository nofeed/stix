defmodule Stix.V21.FixturesTest do
  @moduledoc """
  Fixtures:

    * `test/fixtures/oasis/*.json`: the official examples, copied unchanged from
      https://github.com/oasis-open/cti-stix2-json-schemas (`examples/`), commit
      9af1db41b7b86c06324f899649ae83480134f66e, under the BSD license beside them.
    * `test/fixtures/oasis-common/*.json`: the TLP 2.0 examples, copied unchanged from
      https://github.com/oasis-open/cti-stix-common-objects
      (`extension-definition-specifications/tlp-2.0/examples/`), commit
      248eaa31b9ffdf114fde8039518facdc384636ef, under the license beside them.
    * `test/fixtures/spec-markings.json`: the marking definitions printed in section 7.2.1 of
      the specification.
    * `test/fixtures/spec-examples.json`: the examples printed in sections 4 and 5 of
      https://docs.oasis-open.org/cti/stix/v2.1/stix-v2.1.html (Errata 01). The
      OASIS repository has no sighting example.
    * `test/fixtures/spec-observables.json`: every example of the modelled cyber-observables
      printed anywhere in the specification that has a valid identifier.
  """
  use ExUnit.Case, async: true

  import Stix.Examples, only: [objects: 0, round_trip: 1]

  alias Stix.V21
  alias Stix.V21.Unsupported

  for path <- Path.wildcard("test/fixtures/{oasis,oasis-common}/*.json") do
    test "#{Path.basename(path)} round-trips unchanged" do
      text = File.read!(unquote(path))
      assert {:ok, object} = Stix.decode(text)
      assert round_trip(object) == JSON.decode!(text)
    end
  end

  test "the examples in the specification round-trip unchanged" do
    examples = "test/fixtures/spec-examples.json" |> File.read!() |> JSON.decode!()

    for json <- examples do
      assert {:ok, object} = V21.decode(json)
      refute is_struct(object, Unsupported)
      assert object.custom == %{}
      assert round_trip(object) == json
    end

    types = for {type, _, _} <- objects(), do: type
    assert examples |> Enum.map(& &1["type"]) |> Enum.uniq() |> Enum.sort() == types
  end
end
