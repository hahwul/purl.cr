# purl.cr

A Crystal implementation of the [Package URL (purl) specification](https://github.com/package-url/purl-spec).

## Installation

Add this to your `shard.yml`:

```yaml
dependencies:
  purl:
    github: hahwul/purl.cr
```

Then run `shards install`.

## Usage

```crystal
require "purl"

# Create a PackageURL
purl = Purl::PackageURL.new("npm", "@babel", "core", "7.20.0")
puts purl.to_s # => "pkg:npm/%40babel/core@7.20.0"

# Parse a purl string
purl = Purl::PackageURL.parse("pkg:maven/org.apache.commons/commons-lang3@3.12.0")
puts purl.type      # => "maven"
puts purl.namespace # => "org.apache.commons"
puts purl.name      # => "commons-lang3"
puts purl.version   # => "3.12.0"

# With qualifiers
purl = Purl::PackageURL.new(
  "deb", "debian", "curl", "7.50.3-1",
  qualifiers: {"arch" => "amd64", "distro" => "jessie"}
)
puts purl.to_s # => "pkg:deb/debian/curl@7.50.3-1?arch=amd64&distro=jessie"
```

The constructor takes decoded component strings, and the getters return
decoded values. For example, `foo/bar` in a `generic` name serializes as
`foo%2Fbar`, and the literal text `foo%2Fbar` serializes as `foo%252Fbar`.
A slash separates namespace and subpath segments. For `git` it also separates
segments in the repository name.

ECMA-427 requires lowercase qualifier keys. To import a URL with mixed-case
keys, opt into ASCII case normalization. Values retain their original case.
The parser still rejects encoded keys and keys that collide after folding.

```crystal
purl = Purl::PackageURL.parse("pkg:generic/lib?Arch=Arm64", normalize_qualifier_keys: true)
puts purl.to_s # => "pkg:generic/lib?arch=Arm64"
```

## Conformance checks

Run `crystal spec` to exercise the vendored ECMA-427 cases and seeded
round trips. The [fixture notes](spec/fixtures/purl-spec/README.md) explain
the mixed-case key cases and the case-sensitive git path. Start CI manually
to compare the vendored suite with upstream without updating any files.

## Contributing

1. Fork it (<https://github.com/hahwul/purl.cr/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## License

MIT
