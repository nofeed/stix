# Stix

[STIX 2.1](https://docs.oasis-open.org/cti/stix/v2.1/stix-v2.1.html) (Structured Threat
Information Expression) for Elixir: read, build, validate, version and write cyber threat
intelligence.

It covers attack patterns, campaigns, identities, indicators, intrusion sets, malware, reports,
threat actors, tools, vulnerabilities, relationships, sightings, marking definitions (with TLP 1.0
and 2.0), extension definitions and bundles, and as cyber-observables IPv4 and IPv6 addresses,
domain names, URLs, and files with their predefined extensions, and email addresses. It also parses
simple patterns. Custom object types can have structs of their own (`Stix.V21.CustomObject`).
Other object types are read and written without loss, but their content is not validated, except
for granular markings.

Requires Elixir 1.20 or later. It has no runtime dependencies.

## Installation

Add `stix` to the dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:stix, "~> 0.6.0"}
  ]
end
```

## Usage

```elixir
alias Stix.V21.{Bundle, Indicator, Malware, Relationship}

malware = Malware.new!(name: "Poison Ivy", is_family: true, malware_types: ["trojan"])

indicator =
  Indicator.new!(
    name: "Poison Ivy C2",
    pattern: "[ipv4-addr:value = '198.51.100.3']",
    pattern_type: "stix",
    valid_from: DateTime.utc_now()
  )

indicates =
  Relationship.new!(
    relationship_type: "indicates",
    source_ref: indicator.id,
    target_ref: malware.id
  )

json = Stix.encode!(Bundle.new!(objects: [malware, indicator, indicates]))
{:ok, %Bundle{objects: objects}} = Stix.decode(json)
```

Errors say what is wrong and where:

```elixir
{:error, error} = Malware.new(is_family: true)
error.reason  #=> :required
error.path    #=> ["name"]
Exception.message(error)  #=> "name: is required"
```

Objects are versioned as the specification describes:

```elixir
{:ok, renamed} = Stix.new_version(malware, name: "PoisonIvy")
{:ok, :gt} = Stix.compare_versions(renamed, malware)
{:ok, revoked} = Stix.revoke(renamed)
```

Sets of versions, received in any order, merge into one list, and each object
has one current version. A revoked version stays current. These functions assume
that every version comes from the object's producer, so check versions from
several sources with `Stix.version_conflicts/1` first:

```elixir
versions = Stix.merge_versions([malware, renamed], [revoked])
{:ok, ^revoked} = Stix.latest_version(versions)
[^revoked] = Stix.latest_versions(versions)
[] = Stix.version_conflicts(versions)
```

`Stix.version_conflicts/1` lists what the specification forbids among versions,
such as a version from another creator, a version later than a revocation, or
two versions with the same `modified` and different content.

Cyber-observables have no versions. Their identifier is computed from their content, so it is the
same wherever they are built:

```elixir
alias Stix.V21.{DomainName, IPv4Addr, URL}

address = IPv4Addr.new!(value: "198.51.100.3")
address.id  #=> "ipv4-addr--28bb3599-77cd-5a82-a950-b5bc3caf07c4"

DomainName.new!(value: "example.com", resolves_to_refs: [address.id])
URL.new!(value: "hxxps://example[.]com", defanged: true)
```

Indicators keep their pattern as text. `Stix.Pattern.parse/1` reads the simple ones, with `=`,
and with `ISSUBSET` on addresses:

```elixir
{:ok, pattern} = Stix.Pattern.parse(indicator.pattern)
pattern  #=> {:observation, {:compare, {"ipv4-addr", ["value"]}, :eq, "198.51.100.3"}}

Stix.Pattern.parse("[ipv4-addr:value ISSUBSET '198.51.100.0/24']")
#=> {:ok, {:observation, {:compare, {"ipv4-addr", ["value"]}, :issubset, "198.51.100.0/24"}}}

{:error, error} = Stix.Pattern.parse("[file:size > 10]")
{error.reason, error.position}  #=> {{:unsupported, :until_1_0}, 11}

Stix.Pattern.encode({:observation, {:compare, {"url", ["value"]}, :eq, "it's"}})
#=> "[url:value = 'it\\'s']"
```

`new/1`, `decode/1` and `Stix.new_version/2` validate. Updating a struct directly does not;
pass it to `Stix.V21.decode/1` to validate it again.

Decoding is lenient and building is strict. Custom properties are kept in the `custom` field, a
map with string keys; building fails if it has standard or reserved names, also in nested values,
or values that are not JSON, such as atoms, tuples and `DateTime` structs. Values outside the open
vocabularies are valid. `Stix.V21.Vocabulary.non_suggested/1` lists those
values, and what decoding accepts but building does not: reserved names, `created` and `modified`
without milliseconds, TLP 1.0 markings without a name, and cyber-observables with a UUIDv5 that
their content does not give. Objects put in a bundle may keep these, so
received objects can be republished. Any other violation that the library
checks is an error, also when decoding, and one invalid object makes its whole bundle invalid.

To keep the valid objects of a bundle instead, use the `:partial` mode, which also returns the
index and the error of each object left out:

```elixir
{:ok, bundle, errors} = Stix.decode(json, mode: :partial)
```

The default mode is `:strict`. Unknown options raise `ArgumentError`.

Text that is not valid JSON, or that repeats a key in an object, is still an error as a whole.

Decoding holds the whole input in memory: the text, the parsed JSON and the structs, a few times
the size of the input. Limit the size of what you read from the network before decoding it.

[SPEC_NOTES.md](SPEC_NOTES.md) lists how ambiguous parts of the specification are handled, and
what is not checked.

## Versions

The library follows semantic versioning and stays on 0.x until it covers the whole
specification. This is separate from the STIX version: every object has `spec_version: "2.1"`.

Types that are not modelled yet are `Stix.V21.Unsupported` structs. Only their `type`, `id` and
`granular_markings` are validated. When a later 0.x version
models one, its objects get their own struct, so code that matches on `Unsupported` has to change.

### Upgrading to 0.4

`extension-definition` objects have their own struct, `Stix.V21.ExtensionDefinition`. The
predefined extensions of files are structs too, and are checked when decoding:

```elixir
file.extensions["pdf-ext"]["version"]  # 0.3
file.extensions["pdf-ext"].version     # 0.4
```

An extension under an `extension-definition--` key needs an `extension_type`, also when decoding.
Feeds that leave it out, or give one outside the five kinds, now fail to decode. Decode their
bundles with `mode: :partial` to keep the other objects.

Building checks custom properties named `*_ref`, `*_refs`, `*_hex`, `*_bin` and `*_enc`, and the
patterns of indicators whose `pattern_type` is `stix`.

### Upgrading to 0.3

Objects of the types `domain-name`, `email-addr`, `file`, `ipv4-addr`, `ipv6-addr` and `url` were
`Stix.V21.Unsupported` before. Match on their own struct, and read `object.value` instead of
`object.custom["value"]`:

```elixir
%Unsupported{type: "ipv4-addr", custom: %{"value" => value}}  # 0.2
%IPv4Addr{value: value}                                       # 0.3
```

Invalid ones are now errors. Use the `:partial` mode to leave them out of a bundle.

## Roadmap

- **0.5**: sets of versions.
- **0.6**: `ISSUBSET` on addresses in patterns.
- **0.7**: the remaining domain objects and cyber-observables, their extensions, and language
  content.
- **0.8**: the whole pattern grammar, with semantic checks.
- **0.9**: streaming decoding, and a full conformance run.
- **0.10**: release candidate.
- **1.0**.

TAXII is out of scope.

## Development

[devenv](https://devenv.sh) provides Elixir and Erlang. `devenv shell` enters the environment (or
use direnv), `mix deps.get` fetches dependencies, and `devenv test` runs every check, as CI does.
Each check is also a command: `check-format`, `check-credo`, `check-dialyzer`, `check-tests`,
`check-docs` and `check-output`.

## License

Copyright 2026 Nicholas Wieland. Licensed under the Apache License 2.0; see
[LICENSE](LICENSE). The official examples in `test/fixtures/oasis` and
`test/fixtures/oasis-common` are copyright OASIS Open, under the licenses in those directories.
