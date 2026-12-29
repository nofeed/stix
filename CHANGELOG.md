# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.6.3] - 2026-12-29

### Added

- `Stix.latest_version!/1` is like `Stix.latest_version/1`, but raises `Stix.Error`.

### Changed

- The docs of `Stix.V21.Observable.values/1` say that a defanged file still gives its hashes.
- The docs of `Stix.version_conflicts/1` say that cyber-observables with the same `id` and different
  content are listed there, and are not an error in the other version functions.

## [0.6.2] - 2026-12-28

### Changed

- In `Stix.Pattern.parse/1`, a number, boolean, binary, hexadecimal or timestamp constant after
  `ISSUBSET` is now an invalid pattern instead of an unsupported one, as the STIX grammar allows
  only text there. Building an indicator with such a pattern now fails.

## [0.6.1] - 2026-12-26

### Changed

- When a strict decode finds an error both in a bundle's own properties and in one of its objects,
  it returns the one in the bundle's own properties, as the partial mode already did.
- Decoding a `Stix.V21.Bundle` struct again in strict mode applies the option `types` to the JSON
  maps among its objects, as the partial mode already did. Before, they became
  `Stix.V21.Unsupported`.

### Fixed

- Decoding a bundle validated each object of a custom type twice. It now validates it once.

## [0.6.0] - 2026-12-25

### Changed

- The operator of a comparison in a `Stix.Pattern` tree is `:eq` or `:issubset`. Code that matches
  on `:eq` alone needs a case for `:issubset`.
- `Stix.Pattern.values/1` also returns the `ISSUBSET` comparisons, as
  `{"ipv4-addr", ["value"], "198.51.100.0/24", partial?}`, with the same rules for `partial?` as
  for `=`. Patterns that gave no values before can give some now.

### Added

- `Stix.Pattern.parse/1` reads `ISSUBSET` on `ipv4-addr:value` and `ipv6-addr:value`, inside and
  between the brackets, with `AND`, `OR` and parentheses, and `Stix.Pattern.encode/1` writes it.
  The text is not checked as a network; one without a prefix stands for one address. `ISSUBSET`
  on other properties, `NOT ISSUBSET` and `ISSUPERSET` stay `{:unsupported, :until_1_0}`, at the
  same position as before.

### Fixed

- The `Stix.Pattern` docs said that building an indicator does not parse its pattern. It does,
  when `pattern_type` is `"stix"`, as `Stix.V21.Indicator` says.

## [0.5.4] - 2026-12-23

### Changed

- `Stix.Pattern.values/1`: under an `AND` inside one pair of brackets whose comparisons are all on
  `file`, only the comparisons of hashes stay whole, and the other `file` comparisons, such as of
  `name` or `size`, are partial. A hash identifies the file by itself, and a name or size does
  not. So `[file:hashes.MD5 = '…' AND file:name = 'invoice.pdf']` gives the MD5 whole and the name
  partial. Before, both were whole.
- `Stix.V21.Observable` was an internal module, used with `use`. It is now public, with `values/1`
  and `new/3`, and the old code is behind `use Stix.V21.ObservableSchema`, also internal.

### Added

- `Stix.V21.Observable.values/1` returns the values that a cyber-observable stands for, as
  `{object_type, path, value}`: the `value` of an IPv4 or IPv6 address, domain name, URL or email
  address, unless it is defanged, and each hash of a file, MD5, SHA-1, SHA-256 and SHA-512 first,
  then the other names sorted. Other objects give `[]`.
- `Stix.V21.Observable.new/3` builds the cyber-observable that one such value stands for, from an
  object type, a path and a value. Other types and paths are an error with the new reason
  `:unsupported_value`.

## [0.5.3] - 2026-12-22

### Added

- `Stix.Pattern.values/1` returns the object type, path and value of every `=` comparison in a
  parsed pattern, with `true` when the comparison is partial: joined to another one by `AND`, so
  that it may be harmless alone. Comparisons joined by `AND` inside one pair of brackets, all on
  `file`, are about the same file and stay whole, and `OR` keeps both sides whole. Each object
  type, path and value is listed once, whole if it is whole anywhere in the pattern.
- `Stix.V21.MarkingDefinition.strictest_tlp/1` returns the strictest TLP level among
  marking-definition ids, from `"clear"`, `"green"`, `"amber"`, `"amber+strict"` and `"red"`, or
  `nil` when none is a published TLP marking. TLP 1.0 `white` is given as `"clear"`, and its other
  levels as the TLP 2.0 level of the same name.

## [0.5.2] - 2026-12-22

### Added

- `Stix.V21.MarkingDefinition.tlp_level/1` returns the TLP version and level of a published TLP
  marking id, such as `{"2.0", "amber+strict"}`, and `nil` for any other value. It reads the id
  only.
- `Stix.Timestamp.to_datetime/2` with `precision: :microsecond` returns a `DateTime` with
  microsecond precision, as Ecto's `:utc_datetime_usec` needs, whatever the precision of the
  text. Digits after the sixth are truncated.

### Changed

- Patterns with parentheses parse. `Stix.Pattern.parse/1` reads parentheses around observations
  and around comparisons inside brackets, nested to any depth, and the result has no node for
  them. Patterns that `Stix.Pattern.encode/1` writes with parentheses now parse back. Before, they
  were `{:unsupported, :until_1_0}` at the parenthesis. Qualifiers after a group stay
  `{:unsupported, :until_1_0}`, and empty, unclosed or unopened parentheses are
  `:invalid_pattern`.

## [0.5.1] - 2026-12-22

### Changed

- `Stix.latest_version/1` returns an `:immutable` error at `created` or `created_by_ref` when the
  versions differ in it, as it does for different ids. Before, a copy with another
  `created_by_ref` that was revoked, or with another `created` and a later `modified`, was chosen.
  `Stix.latest_versions/1` and `Stix.merge_versions/2` still accept such versions, and their docs
  say to check versions from several sources with `Stix.version_conflicts/1` first.
- `Stix.version_conflicts/1` no longer reports `:revoked` for a revoked version without a
  `modified`: only revocations that have one are compared with later versions.

### Fixed

- Merging versions no longer computes the canonical JSON of identical copies. Merging 100,000
  versions with 50,000 of them again, as in `scripts/benchmark.exs`, takes a quarter of the time
  it took in 0.5.0.
- `Stix.Timestamp.compare/2` compares `seconds`, and fractions of the same length, without
  trimming them. Decoding was 6% slower in 0.5.0 than in 0.4.1, and is as fast as in 0.4.1 again.

## [0.5.0] - 2026-12-22

### Added

- `Stix.latest_version/1`, `Stix.latest_versions/1` and `Stix.merge_versions/2`, for sets of
  versions in any order. The latest `modified` is current, compared as an instant, and a revoked
  version is current over any that is not. Versions with the same `modified` and different
  content, and objects without versions with the same `id` and different content, are ranked by
  their canonical JSON, so the result never depends on the order of the input.
- `Stix.version_conflicts/1` lists versions that differ in `created` or `created_by_ref`, a
  version later than a revocation, and different content with the same `modified`, or, for
  objects without versions, the same `id`.
- The error reason `:conflicting_content`.

### Changed

- The test suite reads `STIX_MAX_RUNS`, the number of runs of each property test. When it is
  set, tests have no time limit.

## [0.4.2] - 2026-12-21

### Changed

- The message of `:not_in_published_tlp` says "is not in the published TLP definition" instead of
  "marking", because the published TLP 2.0 extension definition reports it too.

### Fixed

- `Stix.V21.decode/2` validates an object of a custom type once instead of twice.
- The docs of `Stix.V21.CustomObject` say that a script that defines custom types needs
  `Mix.install(..., consolidate_protocols: false)`, or their objects cannot be encoded or
  versioned.

## [0.4.1] - 2026-12-21

### Changed

- The published TLP 2.0 extension definition is fixed, as TLP markings are. An
  `extension-definition` with its id must be the published one, also when decoding (custom
  properties may be added), and the built-in definition wins over any other with that id, in a
  bundle or in the option `:extension_definitions`.
- `Stix.V21.decode/1` uses the custom types in the application environment for a single object
  too, and checks extensions against the published TLP 2.0 definition. An object of a configured
  custom type now decodes to its struct instead of `Stix.V21.Unsupported`.

### Added

- `Stix.V21.decode/2`, with the options `:types` and `:extension_definitions` of
  `Stix.decode/2`, to decode objects one by one.

### Fixed

- Checking the names with a suffix in custom properties took time that grew with the square of
  their depth: building and `Stix.V21.Vocabulary.non_suggested/1` took about 0.4 s each on an
  object nested 5,000 levels deep, and a test at 100,000 levels did not finish in a minute. They
  now take linear time: building reports the first, and `non_suggested/1` lists only the first in
  each custom property and each extension.
- `non_suggested/1` no longer converts every object to a map to check `_enc` names.

## [0.4.0] - 2026-12-21

### Breaking

- `extension-definition` objects decode to `Stix.V21.ExtensionDefinition` instead of
  `Stix.V21.Unsupported`.
- The predefined extensions of files (`archive-ext`, `ntfs-ext`, `pdf-ext`, `raster-image-ext`
  and `windows-pebinary-ext`) are structs, such as `Stix.V21.File.PDFExt`, instead of maps, and
  are checked also when decoding. Read `file.extensions["pdf-ext"].version` instead of
  `file.extensions["pdf-ext"]["version"]`.
- An extension under an `extension-definition--` key must have an `extension_type` of the five
  kinds, also when decoding.
- Building rejects custom properties, at any depth and in extensions, whose name ends in `_ref`,
  `_refs`, `_hex` or `_bin` without a value of that kind, and `<name>_enc` without `<name>`.
  Decoding keeps them, and `Stix.V21.Vocabulary.non_suggested/1` lists them.
- Building an indicator with `pattern_type: "stix"` rejects a pattern that is not valid. Patterns
  that use what `Stix.Pattern.parse/1` does not support yet are still accepted.

### Added

- The option `:extension_definitions` of `Stix.decode/2`, `Stix.V21.Bundle.decode/2` and
  `Stix.V21.Vocabulary.non_suggested/2`. Extensions whose definition is known must have an
  `extension_type` that it lists; the definitions in a bundle are known too, and so is the
  published TLP 2.0 extension. `non_suggested` lists the extensions whose definition is not known.
- Custom object types as structs of their own: `use Stix.V21.CustomObject`, and the option
  `:types` of `Stix.decode/2` and `Stix.V21.Bundle.decode/2`, or `config :stix, custom_types:`.

## [0.3.1] - 2026-12-21

### Changed

- `[NOT file:name = 'a']` is the error `:invalid_pattern` instead of `{:unsupported, :until_1_0}`,
  because `NOT` can start a comparison only before `EXISTS`.
- Domain-name labels with other characters than ASCII can also have the middle dot (U+00B7), the
  zero-width non-joiner (U+200C) and the zero-width joiner (U+200D), as in `col·legi.cat`.
- `Stix.Pattern.encode/1` raises `ArgumentError`, naming the part, for anything that is not a
  pattern, such as a nested observation, an empty path or text that is not valid UTF-8.
- `Stix.decode/2` and `Stix.V21.Bundle.decode/2` raise `ArgumentError` when the options are not a
  list.

### Fixed

- Selectors of granular markings are no longer left unchecked when the object cannot be encoded.

## [0.3.0] - 2026-12-20

### Breaking

These types no longer decode to `Stix.V21.Unsupported`, but to their own struct, and are fully
validated: `domain-name`, `email-addr`, `file`, `ipv4-addr`, `ipv6-addr` and `url`.

- Their properties are fields of the struct, such as `address.value`, instead of keys of
  `custom`. That includes `defanged`.
- Invalid ones are errors, which make a bundle invalid unless it is decoded with
  `mode: :partial`.
- `Stix.V21.Unsupported.new/1` rejects these types.

### Added

- The cyber-observables above, as `Stix.V21.DomainName`, `Stix.V21.EmailAddr`, `Stix.V21.File`,
  `Stix.V21.IPv4Addr`, `Stix.V21.IPv6Addr` and `Stix.V21.URL`.
- Building them computes their identifier from their content, as a UUIDv5, so the same content
  always gets the same one. Building with another UUIDv5 is an error. Decoding keeps it, and
  `Stix.V21.Vocabulary.non_suggested/1` lists it.
- Observables with `defanged: true` can have any text as their `value`, such as
  `hxxps://example[.]com`.
- `Stix.Pattern.parse/1` parses patterns made of `=` comparisons with text, `AND` and `OR`. The
  rest of the language is the error `{:unsupported, :until_1_0}`. `Stix.Pattern.encode/1` writes
  them back as text.
- `Stix.Error` has a `position`, which is only set for errors in patterns.

## [0.2.1] - 2026-12-20

### Fixed

- The reserved property name is `phone_numbers`, as in the OASIS schemas, not `phone_number`.
  Building with `phone_numbers` in `custom` is now an error, and `phone_number` is accepted.
- Building with a `DateTime` without milliseconds for `created` or `modified` writes it with
  three sub-second digits, such as `.000`, instead of being an error.
- Building with a value that is not JSON in custom properties, extensions or the `definition` of a
  marking is an error, `{:expected, :json_value}`, at the value's path. Before, such an object
  could not be encoded, or was different when decoded: atoms, atom keys, tuples and structs
  such as `DateTime` have to be converted first.
- Building a `Stix.V21.Unsupported` with the type `action`, which STIX reserves, is an error.

### Changed

- Decoding accepts `created` and `modified` with less than millisecond precision, and
  `Stix.V21.Vocabulary.non_suggested/1` lists them. Building with them is still an error.
- Decoding accepts TLP 1.0 markings without `name`, as in STIX 2.0, and
  `Stix.V21.Vocabulary.non_suggested/1` lists the missing name. Building them is still an error.
- Identifiers can have UUID versions 1 to 8, not only 1 to 5. Generated ones are still version 4.
- `Stix.decode/2` and `Stix.V21.Bundle.decode/2` take any valid options: `mode: :strict`, the
  default, or `mode: :partial`. Unknown options and modes raise `ArgumentError` instead of
  `FunctionClauseError`.
- Validating a struct again reports a value that cannot be encoded as `{:expected, :json_value}`,
  at its path, if the object has granular markings. It was `{:not_encodable, _}` without a path.
- Decoding is about 20% faster.

## [0.2.0] - 2026-12-20

### Breaking

These types no longer decode to `Stix.V21.Unsupported`, but to their own struct, and are fully
validated: `campaign`, `intrusion-set`, `marking-definition`, `report`, `tool` and
`vulnerability`.

Granular markings with a selector that matches no content of the object are an error. On types
that decode to `Stix.V21.Unsupported`, granular markings were not checked at all; now they are
fully validated.

Building with a malformed custom property name reports it at `["custom", name]` instead of
`[name]`, and before any other invalid property.

### Added

- `Stix.decode(text, mode: :partial)` and `Stix.V21.Bundle.decode(json, mode: :partial)` leave
  out the invalid objects of a bundle and return their errors.
- Marking definitions, with statements and the published TLP 1.0 and 2.0 markings
  (`Stix.V21.MarkingDefinition.tlp/2`).
- Campaign, intrusion set, report, tool and vulnerability objects, and the vocabularies
  `report-type-ov` and `tool-type-ov`.

### Fixed

- An attribute named `nil` is an error instead of being ignored.
- `Stix.V21.Unsupported` says that a type has its own module, instead of asking for that type's
  properties.

## [0.1.0] - 2026-12-19

### Added

- STIX 2.1 objects: indicator, malware, threat-actor, attack-pattern, identity,
  relationship and sighting, with validation of properties and constraints.
- Common properties, identifiers, and timestamps that keep their exact precision.
- Object versioning: new versions, revocation and comparison.
- Bundles. Object types that are not modelled yet are read and written without loss.
- Custom properties are preserved.
- Suggested values of the open vocabularies, and a list of an object's other terms.

[Unreleased]: https://github.com/nofeed/stix/compare/v0.6.3...HEAD
[0.6.3]: https://github.com/nofeed/stix/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/nofeed/stix/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/nofeed/stix/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/nofeed/stix/compare/v0.5.4...v0.6.0
[0.5.4]: https://github.com/nofeed/stix/compare/v0.5.3...v0.5.4
[0.5.3]: https://github.com/nofeed/stix/compare/v0.5.2...v0.5.3
[0.5.2]: https://github.com/nofeed/stix/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/nofeed/stix/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/nofeed/stix/compare/v0.4.2...v0.5.0
[0.4.2]: https://github.com/nofeed/stix/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/nofeed/stix/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/nofeed/stix/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/nofeed/stix/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/nofeed/stix/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/nofeed/stix/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/nofeed/stix/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/nofeed/stix/releases/tag/v0.1.0
