# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-19

### Added

- STIX 2.1 objects: indicator, malware, threat-actor, attack-pattern, identity,
  relationship and sighting, with validation of properties and constraints.
- Common properties, identifiers, and timestamps that keep their exact precision.
- Object versioning: new versions, revocation and comparison.
- Bundles. Object types that are not modelled yet are read and written without loss.
- Custom properties are preserved.
- Suggested values of the open vocabularies, and a list of an object's other terms.

[Unreleased]: https://github.com/nofeed/stix/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/nofeed/stix/releases/tag/v0.1.0
