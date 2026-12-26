# Changelog

## v0.3.0

- **Breaking** — Pass decoded names and subpaths to the constructor. Parsing now enforces ECMA-427 escaping, qualifier and package-type rules.
- Added optional input and qualifier limits, explicit qualifier key normalization and redacted debug output.
- Fixed UTF-8 handling, percent encoding and type-specific normalization, with coverage from the official conformance suite.
- Requires Crystal 1.21 or later.

## v0.2.0

- Added normalization rules for npm, PyPI, Maven, Debian, and GitHub purl types
- Type-specific qualifier handling and round-trip-safe encoding
- Expanded spec coverage to 110 examples

## v0.1.0

- First release
