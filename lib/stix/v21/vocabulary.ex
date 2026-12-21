defmodule Stix.V21.Vocabulary do
  @moduledoc """
  The open vocabularies (STIX 2.1 section 10) used by the implemented objects.

  Values outside an open vocabulary are valid, so decoding accepts them. Use
  `non_suggested/1` to find them.
  """

  alias Stix.{Error, Timestamp}
  alias Stix.V21.{Bundle, ExtensionDefinition, Schema}

  @doc """
  Returns the suggested values of a vocabulary. Raises if there is none by that name.

  | Vocabulary | Used by |
  |---|---|
  | `attack-motivation-ov` | intrusion set, threat actor: `primary_motivation`, `secondary_motivations`; threat actor: `personal_motivations` |
  | `attack-resource-level-ov` | intrusion set, threat actor: `resource_level` |
  | `definition_type` (the specification gives it no name) | marking definition: `definition_type` |
  | `hash-algorithm-ov` | external reference, file and its extensions: names in `hashes` and `file_header_hashes` |
  | `identity-class-ov` | identity: `identity_class` |
  | `implementation-language-ov` | malware: `implementation_languages` |
  | `indicator-type-ov` | indicator: `indicator_types` |
  | `industry-sector-ov` | identity: `sectors` |
  | `malware-capabilities-ov` | malware: `capabilities` |
  | `malware-type-ov` | malware: `malware_types` |
  | `pattern-type-ov` | indicator: `pattern_type` |
  | `processor-architecture-ov` | malware: `architecture_execution_envs` |
  | `report-type-ov` | report: `report_types` |
  | `threat-actor-role-ov` | threat actor: `roles` |
  | `threat-actor-sophistication-ov` | threat actor: `sophistication` |
  | `threat-actor-type-ov` | threat actor: `threat_actor_types` |
  | `tool-type-ov` | tool: `tool_types` |
  | `windows-pebinary-type-ov` | file, Windows PE binary extension: `pe_type` |

      iex> Stix.V21.Vocabulary.values("pattern-type-ov")
      ["stix", "pcre", "sigma", "snort", "suricata", "yara"]
  """
  @spec values(String.t()) :: [String.t(), ...]
  def values("attack-motivation-ov") do
    ~w(
      accidental coercion dominance ideology notoriety organizational-gain personal-gain
      personal-satisfaction revenge unpredictable
    )
  end

  def values("attack-resource-level-ov") do
    ~w(
      individual club contest team organization government
    )
  end

  def values("definition_type"), do: ["statement", "tlp"]

  def values("hash-algorithm-ov") do
    ~w(
      MD5 SHA-1 SHA-256 SHA-512 SHA3-256 SHA3-512 SSDEEP TLSH
    )
  end

  def values("identity-class-ov") do
    ~w(
      individual group system organization class unknown
    )
  end

  def values("implementation-language-ov") do
    ~w(
      applescript bash c c++ c# go java javascript lua objective-c perl php powershell
      python ruby rust scala swift typescript visual-basic x86-32 x86-64
    )
  end

  def values("indicator-type-ov") do
    ~w(
      anomalous-activity anonymization benign compromised malicious-activity attribution
      unknown
    )
  end

  def values("industry-sector-ov") do
    ~w(
      agriculture aerospace automotive chemical commercial communications construction
      defense education energy entertainment financial-services government
      emergency-services government-local government-national government-public-services
      government-regional healthcare hospitality-leisure infrastructure dams nuclear water
      insurance legal manufacturing mining non-profit pharmaceuticals retail technology
      telecommunications transportation utilities
    )
  end

  def values("malware-capabilities-ov") do
    ~w(
      accesses-remote-machines anti-debugging anti-disassembly anti-emulation
      anti-memory-forensics anti-sandbox anti-vm captures-input-peripherals
      captures-output-peripherals captures-system-state-data cleans-traces-of-infection
      commits-fraud communicates-with-c2 compromises-data-availability
      compromises-data-integrity compromises-system-availability controls-local-machine
      degrades-security-software degrades-system-updates determines-c2-server emails-spam
      escalates-privileges evades-av exfiltrates-data fingerprints-host hides-artifacts
      hides-executing-code infects-files infects-remote-machines installs-other-components
      persists-after-system-reboot prevents-artifact-access prevents-artifact-deletion
      probes-network-environment self-modifies steals-authentication-credentials
      violates-system-operational-integrity
    )
  end

  def values("malware-type-ov") do
    ~w(
      adware backdoor bot bootkit ddos downloader dropper exploit-kit keylogger ransomware
      remote-access-trojan resource-exploitation rogue-security-software rootkit
      screen-capture spyware trojan unknown virus webshell wiper worm
    )
  end

  def values("pattern-type-ov") do
    ~w(
      stix pcre sigma snort suricata yara
    )
  end

  def values("processor-architecture-ov") do
    ~w(
      alpha arm ia-64 mips powerpc sparc x86 x86-64
    )
  end

  def values("report-type-ov") do
    ~w(
      attack-pattern campaign identity incident indicator intrusion-set malware observed-data
      threat-actor threat-report tool vulnerability
    )
  end

  def values("threat-actor-role-ov") do
    ~w(
      agent director independent infrastructure-architect infrastructure-operator
      malware-author sponsor
    )
  end

  def values("threat-actor-sophistication-ov") do
    ~w(
      none minimal intermediate advanced expert innovator strategic
    )
  end

  def values("threat-actor-type-ov") do
    ~w(
      activist competitor crime-syndicate criminal hacker insider-accidental
      insider-disgruntled nation-state private-sector sensationalist spy terrorist unknown
    )
  end

  def values("tool-type-ov") do
    ~w(
      denial-of-service exploitation information-gathering network-capture
      credential-exploitation remote-access vulnerability-scanning unknown
    )
  end

  def values("windows-pebinary-type-ov"), do: ~w(dll exe sys)

  @doc """
  Lists the terms of an object that its vocabularies do not suggest, including
  custom hash names, each with its path.

  It also lists what decoding accepts but `new/1` does not:

    * Custom properties with a name that STIX reserves. The path of a name ends
      with that name, as in `["custom", "severity"]` or `["hashes", "x_foo"]`.

    * `created` and `modified` with less than millisecond precision, as in
      `{["created"], "2016-04-06T20:03:00Z"}`.

    * The published name of a TLP 1.0 marking that has no `name`, as in
      `{["name"], "TLP:WHITE"}`.

    * The `id` of a cyber-observable if it is a UUIDv5 other than the one that
      its content gives, as in `{["id"], "url--..."}`.

    * Names in custom properties and extensions, at any depth, whose value is not
      what their suffix says (`_ref`, `_refs`, `_hex`, `_bin`), and `<name>_enc`
      without `<name>`, as in `{["custom", "x_a", "b_ref"], "b_ref"}`. Only the
      first in each custom property and each extension is listed.

    * Extensions whose definition is not known, as in
      `{["extensions", "extension-definition--..."], "extension-definition--..."}`.
      The definitions known are those given in the option `:extension_definitions`,
      those among the objects of a bundle, and the published TLP 2.0 extension.
      Nothing is fetched.

      iex> {:ok, identity} = Stix.V21.Identity.new(name: "ACME", sectors: ["energy", "space"])
      iex> Stix.V21.Vocabulary.non_suggested(identity)
      [{["sectors", 1], "space"}]
  """
  @spec non_suggested(Stix.V21.t(), extension_definitions: [Stix.V21.ExtensionDefinition.t()]) ::
          [{Error.path(), String.t()}]
  def non_suggested(value, opts \\ []) do
    opts = Bundle.options!(opts, extension_definitions: [])
    terms(value, Bundle.definitions(value, opts[:extension_definitions]))
  end

  defp terms(%module{} = struct, definitions) do
    reserved =
      for name <- module.__reserved__(),
          is_map_key(struct.custom, name),
          do: {["custom", name], name}

    terms =
      for {name, _presence, type, key} <- module.__properties__(),
          value = Map.fetch!(struct, name),
          not is_nil(value),
          {path, term} <- walk(type, value, definitions),
          do: {[key | path], term}

    undefined =
      for key <- struct |> ExtensionDefinition.defined_extensions() |> Map.keys() |> Enum.sort(),
          not is_map_key(definitions, key),
          do: {["extensions", key], key}

    suffixed = for {path, _error} <- Schema.suffix_violations(struct), do: {path, List.last(path)}

    # A reserved name can also have the wrong value for its suffix.
    Enum.uniq(terms ++ module.deviations(struct) ++ reserved ++ suffixed ++ undefined)
  end

  defp walk({:open_vocab, name}, term, _definitions),
    do: if(term in values(name), do: [], else: [{[], term}])

  defp walk({:struct, _module}, struct, definitions), do: terms(struct, definitions)

  defp walk(:millisecond_timestamp, timestamp, _definitions),
    do: if(Timestamp.milliseconds?(timestamp), do: [], else: [{[], to_string(timestamp)}])

  defp walk({:extensions, known}, extensions, definitions) do
    for {key, _module} <- known,
        is_map_key(extensions, key),
        {path, term} <- terms(extensions[key], definitions),
        do: {[key | path], term}
  end

  defp walk(:hashes, hashes, _definitions),
    do: for(name <- Map.keys(hashes) -- values("hash-algorithm-ov"), do: {[name], name})

  defp walk({:list, type}, values, definitions) do
    for {value, index} <- Enum.with_index(values),
        {path, term} <- walk(type, value, definitions),
        do: {[index | path], term}
  end

  defp walk(_type, _value, _definitions), do: []
end
