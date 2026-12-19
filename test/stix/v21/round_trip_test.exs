defmodule Stix.V21.RoundTripTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Stix.{Generators, V21}

  for module <- [
        V21.AttackPattern,
        V21.Campaign,
        V21.Identity,
        V21.Indicator,
        V21.IntrusionSet,
        V21.Malware,
        V21.MarkingDefinition,
        V21.Relationship,
        V21.Report,
        V21.Sighting,
        V21.ThreatActor,
        V21.Tool,
        V21.Vulnerability
      ] do
    property "#{inspect(module)} round-trips through JSON" do
      check all json <- Generators.json_object(unquote(module)) do
        assert {:ok, %unquote(module){} = object} = V21.decode(json)
        assert {:ok, text} = Stix.encode(object)
        assert JSON.decode!(text) == json
        assert Stix.decode(text) == {:ok, object}
      end
    end
  end
end
