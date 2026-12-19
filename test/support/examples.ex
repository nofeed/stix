defmodule Stix.Examples do
  @moduledoc false
  # Minimal valid JSON for every object type, and assertions on decoding it.

  import ExUnit.Assertions

  alias Stix.{Error, V21}

  alias Stix.V21.{
    AttackPattern,
    Identity,
    Indicator,
    Malware,
    Relationship,
    Sighting,
    ThreatActor
  }

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"

  # Type, module, and the required specific properties with a valid value each,
  # written from the property tables of the specification.
  @objects [
    {"attack-pattern", AttackPattern, %{"name" => "Spear Phishing"}},
    {"identity", Identity, %{"name" => "ACME"}},
    {"indicator", Indicator,
     %{
       "pattern" => "[file:name = 'a']",
       "pattern_type" => "stix",
       "valid_from" => "2016-01-01T00:00:00Z"
     }},
    {"malware", Malware, %{"is_family" => false}},
    {"relationship", Relationship,
     %{
       "relationship_type" => "uses",
       "source_ref" => "malware--#{@uuid}",
       "target_ref" => "ipv4-addr--28bb3599-77cd-5a82-a950-b5bc3caf07c4"
     }},
    {"sighting", Sighting, %{"sighting_of_ref" => "indicator--#{@uuid}"}},
    {"threat-actor", ThreatActor, %{"name" => "Evil Org"}}
  ]

  @spec objects() :: [{String.t(), module(), map()}]
  def objects, do: @objects

  def minimal(type) do
    {^type, _module, specific} = List.keyfind(@objects, type, 0)

    Map.merge(specific, %{
      "type" => type,
      "spec_version" => "2.1",
      "id" => "#{type}--#{@uuid}",
      "created" => "2016-04-06T20:03:48.000Z",
      "modified" => "2016-04-06T20:03:48.000Z"
    })
  end

  def with_reference(reference),
    do: Map.put(minimal("identity"), "external_references", [reference])

  def assert_reference_error(reference, reason, path),
    do: assert_error(with_reference(reference), reason, ["external_references", 0 | path])

  def assert_error(json, reason, path) do
    assert {:error, %Error{reason: ^reason, path: ^path} = error} = V21.decode(json)
    assert is_binary(Exception.message(error))
  end

  def round_trip(object), do: object |> Stix.encode!() |> JSON.decode!()
end
