require "uri"

module Purl
  # Handles percent-encoding/decoding of purl components.
  module Encoder
    private MALFORMED_ESCAPE = /%(?![0-9A-Fa-f]{2})/
    private HEX_DIGITS       = "0123456789ABCDEF"

    # Checks the syntax of percent escapes without decoding the string.
    def self.valid_percent_encoding?(value : String) : Bool
      valid_percent_encoding?(value, value.includes?('%'))
    end

    private def self.valid_percent_encoding?(value : String, escaped : Bool) : Bool
      value.valid_encoding? && (!escaped || !MALFORMED_ESCAPE.matches?(value))
    end

    # Decode a component exactly once. URI.decode leaves malformed escapes
    # as literal text, but a PURL's percent escapes must follow RFC 3986.
    def self.decode(value : String) : String
      escaped = value.includes?('%')
      unless valid_percent_encoding?(value, escaped)
        raise Purl::Error.new("Invalid percent-encoding in #{value.inspect}")
      end
      return value unless escaped
      decoded = URI.decode(value)
      raise Purl::Error.new("Decoded component must be valid UTF-8") unless decoded.valid_encoding?
      decoded
    end

    # Decode a single segment of a slash-delimited path.
    def self.decode_segment(value : String, component : String) : String
      decoded = decode(value)
      if decoded.includes?('/')
        raise Purl::Error.new("Invalid #{component}: segment '#{value}' contains an encoded slash")
      end
      decoded
    end

    # Percent-encode a decoded component or a single segment of a path.
    def self.encode_literal(value : String) : String
      return value if value.to_slice.all? { |byte| safe_char?(byte.chr) }
      String.build { |io| encode_literal(value, io) }
    end

    # ECMA-427 clause 5.4 lists what is left alone: the alphanumeric
    # characters, the punctuation characters "-", ".", "_" and "~", and the
    # colon ":", which "shall not be percent-encoded ... whether used as a
    # Separator Character or otherwise". Everything else is encoded, including
    # "/" wherever it is not acting as a purl separator.
    private def self.safe_char?(char : Char) : Bool
      char.ascii_alphanumeric? ||
        char == '-' || char == '.' || char == '_' || char == '~' || char == ':'
    end

    # Writes the encoded component directly to an IO.
    def self.encode_literal(value : String, io : IO) : Nil
      write_encoded(value, io, preserve_slashes: false)
    end

    # Writes a normalized path, preserving slash separators between segments.
    def self.encode_path(value : String, io : IO) : Nil
      write_encoded(value, io, preserve_slashes: true)
    end

    private def self.write_encoded(value : String, io : IO, *, preserve_slashes : Bool) : Nil
      raise Purl::Error.new("Component must be valid UTF-8") unless value.valid_encoding?
      # Safe characters are all ASCII. Copy each uninterrupted run in
      # one write and escape other bytes directly from the UTF-8 input.
      escape = StaticArray[37_u8, 0_u8, 0_u8] # %HH
      bytes = value.to_slice
      start = 0
      bytes.each_with_index do |byte, i|
        next if safe_char?(byte.chr) || (preserve_slashes && byte == '/'.ord)
        io.write_string(bytes[start, i - start]) if i > start
        escape[1] = HEX_DIGITS.byte_at(byte >> 4)
        escape[2] = HEX_DIGITS.byte_at(byte & 0x0f)
        io.write_string(escape.to_slice)
        start = i + 1
      end
      io.write_string(bytes[start..]) if start < bytes.size
    end
  end
end
