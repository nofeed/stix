defmodule Stix.Examples do
  @moduledoc false
  # Minimal valid JSON for every object type, and assertions on decoding it.

  import ExUnit.Assertions

  alias Stix.{Error, V21}

  alias Stix.V21.{
    AttackPattern,
    Campaign,
    DomainName,
    EmailAddr,
    Identity,
    Indicator,
    IntrusionSet,
    IPv4Addr,
    IPv6Addr,
    Malware,
    Relationship,
    Report,
    Sighting,
    ThreatActor,
    Tool,
    URL,
    Vulnerability
  }

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"

  # Type, module, and the required specific properties with a valid value each,
  # written from the property tables of the specification.
  @objects [
    {"attack-pattern", AttackPattern, %{"name" => "Spear Phishing"}},
    {"campaign", Campaign, %{"name" => "Glass Gazelle"}},
    {"identity", Identity, %{"name" => "ACME"}},
    {"indicator", Indicator,
     %{
       "pattern" => "[file:name = 'a']",
       "pattern_type" => "stix",
       "valid_from" => "2016-01-01T00:00:00Z"
     }},
    {"intrusion-set", IntrusionSet, %{"name" => "Bobcat Breakin"}},
    {"malware", Malware, %{"is_family" => false}},
    {"relationship", Relationship,
     %{
       "relationship_type" => "uses",
       "source_ref" => "malware--#{@uuid}",
       "target_ref" => "ipv4-addr--28bb3599-77cd-5a82-a950-b5bc3caf07c4"
     }},
    {"report", Report,
     %{
       "name" => "Black Vine",
       "published" => "2016-01-20T17:00:00Z",
       "object_refs" => ["campaign--#{@uuid}"]
     }},
    {"sighting", Sighting, %{"sighting_of_ref" => "indicator--#{@uuid}"}},
    {"threat-actor", ThreatActor, %{"name" => "Evil Org"}},
    {"tool", Tool, %{"name" => "VNC"}},
    {"vulnerability", Vulnerability, %{"name" => "Heartbleed"}}
  ]

  # The same for cyber-observables.
  @observables [
    {"domain-name", DomainName, %{"value" => "example.com"}},
    {"email-addr", EmailAddr, %{"value" => "john@example.com"}},
    {"file", V21.File, %{"name" => "foo.dll"}},
    {"ipv4-addr", IPv4Addr, %{"value" => "198.51.100.3"}},
    {"ipv6-addr", IPv6Addr, %{"value" => "2001:0db8::/96"}},
    {"url", URL, %{"value" => "https://example.com/research/index.html"}}
  ]

  @spec objects() :: [{String.t(), module(), map()}]
  def objects, do: @objects

  @spec observables() :: [{String.t(), module(), map()}]
  def observables, do: @observables

  def minimal(type) do
    {^type, _module, specific} = List.keyfind(@objects ++ @observables, type, 0)
    common = %{"type" => type, "id" => "#{type}--#{@uuid}"}

    versioned = %{
      "spec_version" => "2.1",
      "created" => "2016-04-06T20:03:48.000Z",
      "modified" => "2016-04-06T20:03:48.000Z"
    }

    if List.keymember?(@objects, type, 0),
      do: specific |> Map.merge(common) |> Map.merge(versioned),
      else: Map.merge(specific, common)
  end

  def with_reference(reference),
    do: Map.put(minimal("identity"), "external_references", [reference])

  def assert_reference_error(reference, reason, path),
    do: assert_error(with_reference(reference), reason, ["external_references", 0 | path])

  def assert_error(json, reason, path) do
    assert {:error, %Error{reason: ^reason, path: ^path} = error} = V21.decode(json)
    assert is_binary(Exception.message(error))
  end

  def any_values, do: [nil, true, 1, 1.5, "a", "", [], ["a"], [nil], [%{}], %{}, %{"a" => 1}]

  # In each property, any JSON value is either kept or an error with a path.
  def assert_handles_any_value(json, module) do
    for value <- any_values(), {_name, _presence, _type, key} <- module.__properties__() do
      case V21.decode(Map.put(json, key, value)) do
        {:ok, object} ->
          assert Map.fetch!(round_trip(object), key) == value
          assert is_list(V21.Vocabulary.non_suggested(object))

        {:error, %Error{path: path}} ->
          assert path != []
      end
    end
  end

  def round_trip(object), do: object |> Stix.encode!() |> JSON.decode!()
end
