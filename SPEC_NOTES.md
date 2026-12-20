# Specification notes

How this library reads [STIX 2.1 Errata 01](https://docs.oasis-open.org/cti/stix/v2.1/stix-v2.1.html)
where the text is ambiguous, or differs from the
[OASIS JSON schemas](https://github.com/oasis-open/cti-stix2-json-schemas).

The principle is a lenient consumer and a strict producer.

Decoding keeps custom content and terms outside the vocabularies. It also keeps what building and
versioning reject: reserved names, `created` and `modified` without milliseconds, TLP 1.0 markings
without a name, and cyber-observables whose UUIDv5 does not match their content. `Stix.V21.Vocabulary.non_suggested/1` lists all of these except custom
content. Any other violation is an error.

Building and versioning also reject values in custom properties, extensions and marking definitions
that are not JSON. Only strings, numbers, booleans, `nil`, lists, and maps with string keys are
accepted. The other rules of the specification for values inside custom properties and extensions,
such as that lists must not be empty (section 2.12), are not checked yet. That is planned for 0.4.

| Section | Topic | What the library does |
|---|---|---|
| 2.3 | Repeated JSON keys | An error, in any JSON object that `Stix.decode/1` and `Stix.decode/2` read. Functions that take decoded JSON, such as `Stix.V21.Bundle.decode/2`, cannot see them. |
| 2.5 | URLs | Must be valid under RFC 3986 and have a scheme. IPv6 zone identifiers and the `v1.` address form are not supported. |
| 2.5, 2.7 | Hash names | Custom names are accepted if they are 3-250 ASCII letters, digits, `-` or `_`, although section 2.5 says the names MUST come from `hash-algorithm-ov`. MD5 and SHA values must be hexadecimal of the right length. |
| 2.8 | Integers | The `size` of a file is at most 2^53 - 1. Integers in custom content are not limited. |
| 2.9 | UUID version | Generates version 4, and version 5 for cyber-observables. Accepts versions 1 to 8 (RFC 9562), although the specification refers to RFC 4122, which has 1 to 5. |
| 2.9, 3.4 | Deterministic identifiers | Building a cyber-observable without `id` computes its UUIDv5 from the contributing properties, as canonical JSON (RFC 8785). A given `id` of another UUID version is accepted, because the specification says SHOULD. A given UUIDv5 has to match, although it could come from another namespace or algorithm. Decoding keeps any, and `Stix.V21.Vocabulary.non_suggested/1` lists a UUIDv5 that does not match. Objects inside a bundle are exempt, as with reserved names. The digits are compared without regard to case. |
| 2.9, 3.4 | Printed identifiers | Five examples in the specification have an identifier that no choice of properties reproduces: `email-addr--9b7e29b3…`, `file--1b40e321…`, `file--39643577…`, `file--9a1f834d…` and `file--ba8965d8…`. Section 3.4 says that some may not be accurate. The other examples of the modelled types match. A sixth, `file-1389b98d…`, is not a valid identifier. |
| 2.9, 6.7 | Hash in a file's identifier | The first of MD5, SHA-1, SHA-256 and SHA-512. If there is none of these, the hash whose name sorts first. The specification gives no order there, and the Python reference library takes the first in the document, so its identifiers can differ. They are kept and listed, as above. |
| 2.9 | Numbers in a file's identifier | RFC 8785 writes numbers as 64-bit floats, so integers beyond 2^53 are rounded. Integers too large for a float keep all their digits. |
| 2.10 | Hexadecimal | Upper-case digits are accepted, although the text says lower-case, because the specification's own example has them and the schemas accept them. |
| 2.14 | Open vocabularies | Any string is accepted. `Stix.V21.Vocabulary.non_suggested/1` lists terms outside the vocabularies, and custom hash names. |
| 2.16 | Timestamps | Any number of sub-second digits is kept. A leap second is accepted at 23:59:60 only. `created` and `modified` MUST have milliseconds. Decoding keeps them as written if they have less, and `Stix.V21.Vocabulary.non_suggested/1` lists them. When building, a `DateTime` gets at least three digits, and text or a `Stix.Timestamp` with fewer is an error. |
| 3.1, 11.1 | Custom properties | Kept in the `custom` field, also on nested types and bundles. The name must be 3-250 characters of `a-z0-9_`, starting with a letter. When building, a standard property name in `custom` is an error, and `custom: nil` means no custom properties. |
| 3.1 | Reserved type | The OASIS validator reserves the object type `action`. Building a `Stix.V21.Unsupported` with it is an error. Decoding keeps it, and a bundle can contain it. |
| 3.2, 3.8 | `defanged` and reserved names | `defanged`, `severity`, `username`, `phone_numbers` and `action` MUST NOT appear on these objects. Decoding keeps them in `custom`, and `Stix.V21.Vocabulary.non_suggested/1` lists them. Building with them is an error, also in nested values, and so is a new version (or a revocation) until they are removed. Objects inside a bundle are exempt, so that received objects can be republished. `defanged` is allowed on `Stix.V21.Unsupported`, because cyber-observables have it, and is a property of the modelled ones. The name `phone_numbers` is that of the OASIS schemas and validator. |
| 3.2 | `created` and `modified` | Building needs milliseconds and decoding does not: see section 2.16. A new version keeps a `created` that was decoded without them, because it cannot change, and its `modified` always has them. Objects inside a bundle are exempt, as with reserved names. |
| 3.2 | `lang` | Must be well formed under RFC 5646. Subtags are not looked up in the registry. |
| 3.2 | `extensions` | Must not be empty. Keys are `extension-definition--<uuid>` or end in `-ext`. Values are not checked, except that they must be JSON when building. |
| 3.6 | New versions | `modified` is the current time, or 1 ms after the previous value if the clock has not passed it. `type`, `spec_version`, `id`, `created` and `created_by_ref` cannot change; repeating the same value is accepted, in any form. |
| 4.1 | CAPEC ids | On attack patterns, references with source name `capec` need an id like `CAPEC-163`. A CAPEC id under another source name is accepted, although the text says the source name MUST be `capec`. |
| 4.11 | Malware `is_family` | Required, as in the schemas, although the text says optional. |
| 4.16 | Report `object_refs` | Any type is accepted except `bundle`, which is not a STIX Object. |
| 4.19 | CVE ids | On vulnerabilities, references with source name `cve` need an id like `CVE-2014-0160`. As with CAPEC, a CVE id under another source name is accepted. |
| 5.1, 5.2 | Reference targets | References to relationship, sighting, bundle and meta objects are rejected; for `sighting_of_ref`, cyber-observables too. Custom types are accepted, because their category cannot be known from the name. |
| 5.2 | Sighting `summary` | A boolean, as in the schemas, although the text says string. Its default is `false`; an absent value is `nil`. |
| 3.2, 6 | Cyber-observables | `created`, `modified`, `created_by_ref`, `revoked`, `labels`, `confidence`, `lang` and `external_references` do not apply to them, so they are treated as reserved names. There are no versions. `spec_version` is added when building, and stays absent when decoding. |
| 3.2, 6 | `defanged` | If it is `true`, the `value` of an address, domain name or URL can be any text but the empty one, also when building. The specification does not say whether it still has to be valid. |
| 6.4 | Domain names | Labels of 1-63 letters, digits, hyphens and underscores, and 253 bytes in total, without counting one final dot. Labels with other characters can have any but spaces, dots and control characters, and no limit of their own, because the limit applies to their Punycode form. |
| 6.5 | Email addresses | Text on both sides of exactly one `@` outside quotes, without spaces or a display name. The rest of RFC 5322 is not checked. |
| 6.7 | Files | `name_enc` and `mime_type` are any text: they are not looked up in the IANA registries. The contents of the predefined extensions, such as `pdf-ext`, are not checked yet. That is planned for 0.4. They do contribute to the identifier. `contains_refs` cannot have known types that are not cyber-observables; custom types are accepted. |
| 6.8, 6.9 | IP addresses | An address with an optional CIDR size. Numbers in IPv4 cannot have leading zeros. IPv6 zones, as in `fe80::1%eth0`, are not supported. The identifier comes from the text, so two forms of an address have different ones. |
| 7.2.1 | Marking definitions | `modified`, `revoked`, `labels`, `confidence`, `lang` and `defanged` do not apply to them, so they are treated as reserved names. There are no new versions. A `definition_type` other than `statement` and `tlp` is accepted, with any non-empty `definition`; `Stix.V21.Vocabulary.non_suggested/1` lists it. A marking definition cannot refer to itself. |
| 7.2.1 | TLP | Only the published markings are accepted, also when decoding, because other instances MUST NOT be used: TLP 1.0 from section 7.2.1.4, and TLP 2.0 from [cti-stix-common-objects](https://github.com/oasis-open/cti-stix-common-objects), commit `248eaa31`. Every standard property must be as published, and no other may be present, so a marking cannot contradict itself. Custom properties may be added. A TLP 1.0 marking may lack its `name` when decoding, because STIX 2.0 had none; `Stix.V21.Vocabulary.non_suggested/1` lists the missing name, and building without it is an error. Identifiers are compared exactly as written, so a published id in upper case is not recognised as TLP. |
| 7.2.3 | Granular markings | Selectors that match no content of the object are an error, also when decoding. They use the names in the JSON, so custom properties are selected directly, without `custom`. Indexes have at most nine digits. Granular markings are also validated on types that are not modelled yet, but reserved names inside those are neither rejected nor listed. |
| 8 | Bundles | A bundle cannot contain a bundle. Object types that are not modelled yet are kept unchanged; only their `type`, `id` and `granular_markings` are checked. The `:partial` mode of `Stix.decode/2` and `Stix.V21.Bundle.decode/2` leaves out invalid objects and reports them; `objects` is absent if none is left, because lists cannot be empty. STIX 2.0 objects, which have no `spec_version`, are errors in a bundle if their type is modelled, so the `:partial` mode leaves them out. |
| 9 | Patterns | `Stix.Pattern.parse/1` reads `=` (or `==`, as in the [official grammar](https://github.com/oasis-open/cti-stix2-json-schemas/blob/master/pattern_grammar/STIXPattern.g4)) with text, `AND` and `OR`. All else in the grammar, including list indexes such as `[*]` and comments, is not supported until 1.0. If a pattern has several problems, the first is reported. Property names with a hyphen need quotes, as in `hashes.'SHA-256'`. Property names are not checked against the object type. Decoding and building an indicator do not parse its pattern. |
