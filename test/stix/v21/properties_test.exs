defmodule Stix.V21.PropertiesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Stix.{Generators, Timestamp, V21}

  for module <- [
        V21.AttackPattern,
        V21.Identity,
        V21.Indicator,
        V21.Malware,
        V21.Relationship,
        V21.Sighting,
        V21.ThreatActor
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

  property "timestamps print as they were read" do
    check all text <- Generators.timestamp() do
      assert {:ok, timestamp} = Timestamp.parse(text)
      assert to_string(timestamp) == text
    end
  end

  property "timestamps compare like the instants they represent" do
    check all a <- Generators.timestamp(0..6), b <- Generators.timestamp(0..6) do
      {:ok, a} = Timestamp.parse(a)
      {:ok, b} = Timestamp.parse(b)

      assert Timestamp.compare(a, b) ==
               DateTime.compare(Timestamp.to_datetime(a), Timestamp.to_datetime(b))
    end
  end
end
