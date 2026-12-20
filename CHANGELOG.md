# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/nofeed/stix/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/nofeed/stix/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/nofeed/stix/releases/tag/v0.1.0
