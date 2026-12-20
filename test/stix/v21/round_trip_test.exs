defmodule Stix.V21.RoundTripTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Stix.{Generators, V21}

  for {type, module} <- V21.modules(), type != "bundle" do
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
