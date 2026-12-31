module Purl
  # Parses Package URL strings following the right-to-left algorithm
  # specified by the purl spec (ECMA-427).
  module Parser
    # Valid qualifier key pattern: starts with lowercase letter, contains only [a-z0-9._\-]
    QUALIFIER_KEY_PATTERN = PackageURL::QUALIFIER_KEY_PATTERN

    # Parses a Package URL string and returns a PackageURL instance.
    # Optionally repair mixed-case ASCII qualifier keys before validation.
    # Set max_bytes to reject oversized raw input before trimming or decoding.
    # Set max_qualifiers to limit the number of nonempty qualifier values.
    def self.parse(purl_string : String, *, normalize_qualifier_keys : Bool = false, max_bytes : Int32? = nil, max_qualifiers : Int32? = nil) : PackageURL
      check_qualifier_limit(max_qualifiers)
      if max_bytes
        raise ArgumentError.new("max_bytes must be non-negative") if max_bytes < 0
        raise Purl::Error.new("Package URL exceeds #{max_bytes} bytes") if purl_string.bytesize > max_bytes
      end
      # The parser runs regexes over raw pieces before PackageURL validates
      # the decoded components, and those raise ArgumentError on invalid UTF-8.
      raise Purl::Error.new("Invalid Package URL: not valid UTF-8") unless purl_string.valid_encoding?
      remainder = purl_string.strip
      raise Purl::Error.new("Invalid Package URL: empty string") if remainder.empty?

      # Split the subpath and qualifiers from the right before parsing the package coordinates.
      subpath : String? = nil
      if idx = remainder.rindex('#')
        raw_subpath = remainder[(idx + 1)..]
        remainder = remainder[...idx]
        raise Purl::Error.new("Repeated unencoded '#' in Package URL") if remainder.includes?('#')
        subpath = decode_path(raw_subpath, "subpath")
      end

      qualifiers : Hash(String, String)? = nil
      if idx = remainder.rindex('?')
        qualifiers_raw = remainder[(idx + 1)..]
        remainder = remainder[...idx]
        raise Purl::Error.new("Repeated unencoded '?' in Package URL before the subpath") if remainder.includes?('?')
        qualifiers = parse_qualifiers(qualifiers_raw, normalize_keys: normalize_qualifier_keys, max_qualifiers: max_qualifiers)
      end

      idx = remainder.index(':')
      raise Purl::Error.new("Invalid Package URL: missing 'pkg:' scheme") unless idx
      scheme = remainder[...idx]
      remainder = remainder[(idx + 1)..]

      unless scheme.downcase(Unicode::CaseOptions::ASCII) == PackageURL::SCHEME
        raise Purl::Error.new("Invalid Package URL: scheme must be 'pkg', got '#{scheme}'")
      end

      # Remove leading slashes (e.g., "pkg://type/..." → "type/...")
      remainder = remainder.lstrip('/')

      idx = remainder.index('/')
      raise Purl::Error.new("Invalid Package URL: missing type or name") unless idx
      type = remainder[...idx].downcase(Unicode::CaseOptions::ASCII)
      remainder = remainder[(idx + 1)..]

      version : String? = nil
      if idx = version_separator_index(remainder)
        version = Encoder.decode(remainder[(idx + 1)..])
        remainder = remainder[...idx]
      else
        # how-to-parse strips "all trailing '/' characters" before splitting
        # off the name, and ECMA-427 5.6.4 says they "are not significant and
        # should be stripped", so `pkg:npm/foo/` names "foo", just as building
        # with the name "foo/" does. This only applies when no version
        # follows: a slash right before the `@` leaves no name at all, and
        # the conformance suite requires `pkg:swift/github.com/Alamofire/@5.4.3`
        # to fail.
        remainder = remainder.rstrip('/')
      end

      # A git namespace is the host and its name is the remaining repository
      # path. Other types split off a single name from the right.
      namespace : String? = nil
      if type.in?(TypeRules::SLASHED_NAME_TYPES)
        host, _, repository = remainder.lstrip('/').partition('/')
        namespace = Encoder.decode_segment(host, "namespace")
        name = Encoder.decode(repository)
      elsif idx = remainder.rindex('/')
        namespace = decode_path(remainder[...idx], "namespace")
        name = Encoder.decode(remainder[(idx + 1)..])
      else
        name = Encoder.decode(remainder)
      end

      PackageURL.new(type, namespace, name, version, qualifiers, subpath)
    end

    # Locates the `@` that separates the version.
    #
    # The version always trails the name, so the separator can only live in
    # the last path segment. Taking the rightmost `@` anywhere in the
    # remainder misreads an unencoded npm scope — `pkg:npm/@babel/core` has to
    # parse as namespace "@babel" / name "core", not as an empty name with the
    # version "babel/core". Confining the search to the final segment also
    # keeps genuinely nameless purls invalid, since `pkg:cran/@0.9.1` still
    # splits into an empty name and the version "0.9.1".
    private def self.version_separator_index(remainder : String) : Int32?
      # Trailing slashes do not open a new segment: in `foo@1.0/` the `@`
      # still sits in the last one, as the right-to-left split finds it.
      idx = remainder.rindex('@') || return
      slash = remainder.rstrip('/').rindex('/')
      idx unless slash && slash > idx
    end

    private def self.decode_path(raw : String, component : String) : String
      # The whole input is already valid UTF-8. Without escapes there are
      # no encoded separators to check and the path is already decoded.
      return raw unless raw.includes?('%')

      # Literal slashes pass through URI decoding unchanged. Decode the
      # path once unless an encoded separator needs a segment-specific error.
      unless /%2[fF]/.matches?(raw)
        begin
          return Encoder.decode(raw)
        rescue Purl::Error
          # Re-run invalid paths segment by segment for the original error.
        end
      end

      String.build do |io|
        separator = ""
        raw.split('/') do |segment|
          io << separator << Encoder.decode_segment(segment, component)
          separator = "/"
        end
      end
    end

    private def self.check_qualifier_limit(limit : Int32?) : Nil
      raise ArgumentError.new("max_qualifiers must be non-negative") if limit && limit < 0
    end

    # Parses qualifier query string into a hash of key-value pairs.
    # With `normalize_keys`, fold ASCII case before checking uniqueness.
    # The optional max_qualifiers limit excludes values dropped as empty.
    def self.parse_qualifiers(raw : String, *, normalize_keys : Bool = false, max_qualifiers : Int32? = nil) : Hash(String, String)?
      check_qualifier_limit(max_qualifiers)
      raise Purl::Error.new("Invalid qualifier string: not valid UTF-8") unless raw.valid_encoding?
      return if raw.empty?
      # Bound the estimate by a short sample, including for inputs with
      # a tiny qualifier limit or a large number of empty fields.
      sample = raw.to_slice[0, Math.min(raw.bytesize, 512)]
      capacity = Math.min(sample.count('&'.ord.to_u8) + 1, Math.min(max_qualifiers || 64, 64))
      result = Hash(String, String).new(initial_capacity: capacity)
      offset = 0
      while offset < raw.bytesize
        start = offset
        stop = raw.byte_index('&', start) || raw.bytesize
        offset = stop == raw.bytesize ? stop : stop + 1
        next if stop == start
        # Locate just the first equals sign inside this pair. Values may
        # contain more equals signs, including in unescaped input.
        segment = raw.to_slice[start, stop - start]
        unless sep = segment.index('='.ord.to_u8)
          pair = raw.byte_slice(start, segment.size)
          raise Purl::Error.new("Invalid qualifier '#{pair}': expected a key=value pair")
        end
        next if sep == segment.size - 1
        key = raw.byte_slice(start, sep)
        # ECMA-427 §5.6.6 requires lowercase ASCII keys. Only the opt-in
        # remediation path folds case, without decoding percent escapes.
        key = key.downcase(Unicode::CaseOptions::ASCII) if normalize_keys
        unless PackageURL.valid_qualifier_key?(key)
          raise Purl::Error.new("Invalid qualifier key '#{key}': must start with a lowercase letter and contain only lowercase ASCII letters, digits, '.', '_' or '-'")
        end
        # ECMA-427: "Each key shall be unique among all the keys of the
        # qualifiers component." Silently keeping the last occurrence would
        # discard data from an invalid purl without telling the caller —
        # `?arch=amd64&arch=i386` would resolve to a single arch.
        if result.has_key?(key)
          raise Purl::Error.new("Duplicate qualifier key '#{key}': each key must appear at most once")
        end
        if max_qualifiers && result.size >= max_qualifiers
          raise Purl::Error.new("Package URL exceeds max_qualifiers")
        end
        value = raw.byte_slice(start + sep + 1, segment.size - sep - 1)
        result[key] = Encoder.decode(value)
      end
      result.empty? ? nil : result
    end
  end
end
