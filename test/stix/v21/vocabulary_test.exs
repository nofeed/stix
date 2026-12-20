defmodule Stix.V21.VocabularyTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [minimal: 1, with_reference: 1]

  doctest Stix.V21.Vocabulary

  alias Stix.V21
  alias Stix.V21.{Bundle, Vocabulary}

  test "accept every suggested value, and others, which are listed" do
    for {type, name, vocabulary, list?} <- [
          {"identity", "identity_class", "identity-class-ov", false},
          {"identity", "sectors", "industry-sector-ov", true},
          {"indicator", "indicator_types", "indicator-type-ov", true},
          {"indicator", "pattern_type", "pattern-type-ov", false},
          {"intrusion-set", "resource_level", "attack-resource-level-ov", false},
          {"intrusion-set", "primary_motivation", "attack-motivation-ov", false},
          {"intrusion-set", "secondary_motivations", "attack-motivation-ov", true},
          {"report", "report_types", "report-type-ov", true},
          {"tool", "tool_types", "tool-type-ov", true},
          {"malware", "malware_types", "malware-type-ov", true},
          {"malware", "architecture_execution_envs", "processor-architecture-ov", true},
          {"malware", "implementation_languages", "implementation-language-ov", true},
          {"malware", "capabilities", "malware-capabilities-ov", true},
          {"threat-actor", "threat_actor_types", "threat-actor-type-ov", true},
          {"threat-actor", "roles", "threat-actor-role-ov", true},
          {"threat-actor", "sophistication", "threat-actor-sophistication-ov", false},
          {"threat-actor", "resource_level", "attack-resource-level-ov", false},
          {"threat-actor", "primary_motivation", "attack-motivation-ov", false},
          {"threat-actor", "secondary_motivations", "attack-motivation-ov", true},
          {"threat-actor", "personal_motivations", "attack-motivation-ov", true}
        ] do
      terms = &if(list?, do: [&1], else: &1)
      path = if list?, do: [name, 0], else: [name]

      for term <- Vocabulary.values(vocabulary) do
        object = V21.decode!(Map.put(minimal(type), name, terms.(term)))
        assert Vocabulary.non_suggested(object) == []
      end

      object = V21.decode!(Map.put(minimal(type), name, terms.("home-made")))
      assert Vocabulary.non_suggested(object) == [{path, "home-made"}]
    end
  end

  test "have the terms of sections 10.22 and 10.26" do
    assert Enum.sort(Vocabulary.values("report-type-ov")) ==
             ~w(attack-pattern campaign identity incident indicator intrusion-set malware
                observed-data threat-actor threat-report tool vulnerability)

    assert Enum.sort(Vocabulary.values("tool-type-ov")) ==
             ~w(credential-exploitation denial-of-service exploitation information-gathering
                network-capture remote-access unknown vulnerability-scanning)
  end

  test "custom hash names are listed, also inside bundles" do
    hashes = %{"x_foo" => "z", "MD5" => String.duplicate("a", 32)}
    object = with_reference(%{"source_name" => "a", "description" => "b", "hashes" => hashes})
    bundle = Bundle.new!(objects: [V21.decode!(object)])

    assert Vocabulary.non_suggested(bundle) ==
             [{["objects", 0, "external_references", 0, "hashes", "x_foo"], "x_foo"}]
  end
end
