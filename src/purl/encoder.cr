require "uri"

module Purl
  # Handles percent-encoding/decoding of purl components.
  module Encoder
    private MALFORMED_ESCAPE = /%(?![0-9A-Fa-f]{2})/
    private HEX_DIGITS       = "0123456789ABCDEF"

    # Checks the syntax of percent escapes without decoding the string.
    def self.valid_percent_encoding?(value : String) : Bool
      value.valid_encoding? && !MALFORMED_ESCAPE.matches?(value)
    end

    # Decode a component exactly once. URI.decode leaves malformed escapes
    # as literal text, but a PURL's percent escapes must follow RFC 3986.
    def self.decode(value : String) : String
      unless valid_percent_encoding?(value)
        raise Purl::Error.new("Invalid percent-encoding in #{value.inspect}")
      end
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
      raise Purl::Error.new("Component must be valid UTF-8") unless value.valid_encoding?
      value.each_char do |char|
        if safe_char?(char)
          io << char
        else
          char.each_byte do |byte|
            io << '%' << HEX_DIGITS[(byte >> 4)] << HEX_DIGITS[(byte & 0x0f)]
          end
        end
      end
    end
  end
end
