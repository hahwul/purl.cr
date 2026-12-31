require "../src/purl"
require "digest/crc32"

# Measure the operation only. Keep the result live and verify it outside the loop.
private def measure(&)
  # A fixed amount of work lets external tools compare CPU time and peak RSS.
  if ARGV.includes?("--fixed")
    before = GC.stats.total_bytes
    start = Time.instant
    value = yield
    99.times { value = yield }
    elapsed = (Time.instant - start).total_nanoseconds
    allocated = GC.stats.total_bytes - before
    return {Digest::CRC32.checksum(value.to_s), elapsed / 100, allocated / 100}
  end

  value = yield
  count = 1
  loop do
    start = Time.instant
    count.times { value = yield }
    break if Time.instant - start >= 1.millisecond || count >= 65536
    count *= 2
  end

  times = [] of Float64
  allocations = [] of Float64
  5.times do
    before = GC.stats.total_bytes
    start = Time.instant
    count.times { value = yield }
    times << (Time.instant - start).total_nanoseconds / count
    allocations << (GC.stats.total_bytes - before) / count
  end
  {Digest::CRC32.checksum(value.to_s), times.sort![2], allocations.sort![2]}
end

private def run_case(op, fixture, size)
  if op.in?({"qualifier-map", "qualifier-limit", "repair-case", "parse-map", "render-map"})
    return run_batch_case(op, fixture, size)
  end

  if op.in?({"parse-ns", "parse-sub", "try-path", "versioned", "canonical"})
    return run_extended_case(op, fixture, size)
  end

  atom = case fixture
         when "plain"    then "lib"
         when "mixed"    then "Lib_Core"
         when "spaces"   then "lib core"
         when "unicode"  then "모듈"
         when "reserved" then "@x+?"
         else                 raise "Unknown fixture"
         end
  text = atom * size
  path = Array.new(size, atom).join('/')
  package = Purl::PackageURL.new("generic", path, text, "1.0", {"src" => text, "arch" => "all"}, path)
  url = package.to_s
  case op
  when "encode"    then measure { Purl::Encoder.encode_literal(text) }
  when "namespace" then measure { Purl::Normalizer.normalize_namespace("generic", path) }
  when "subpath"   then measure { Purl::Normalizer.normalize_subpath("generic", path) }
  when "serialize" then measure { package.to_s }
  when "parse"     then measure { Purl::PackageURL.parse(url).name }
  else                  raise "Unknown operation"
  end
end

private def run_extended_case(op, fixture, size)
  part = case fixture
         when "space"       then "some%20file"
         when "utf8"        then "%EB%AA%A8%EB%93%88"
         when "punctuation" then "a%3Fb%23c"
         when "percent"     then "file%252F"
         when "sparse"      then "simple"
         else                    raise "Unknown segment"
         end
  path = Array.new(size, part).join('/')
  path += "/last%20part" if fixture == "sparse"
  prefix = "pkg:generic/"
  ns = "#{prefix}#{path}/lib"
  sub = "#{prefix}lib##{path}"
  versioned = "#{ns}@1.2"
  full = "#{ns}@2.0?target=all##{path}"
  case op
  when "parse-ns"  then measure { Purl::PackageURL.parse(ns).namespace }
  when "parse-sub" then measure { Purl::PackageURL.parse(sub).subpath }
  when "try-path"  then measure { Purl::PackageURL.parse?(full).try(&.namespace) }
  when "versioned" then measure { Purl::PackageURL.parse(versioned).namespace }
  when "canonical" then measure { Purl::PackageURL.parse(full).to_s }
  else                  raise "Unknown task"
  end
end

private def run_batch_case(op, fixture, size)
  pairs = Array.new(size) do |i|
    value = case fixture
            when "simple-values"  then "abc#{i}"
            when "escaped-values" then "a%20b%23c"
            when "extra-equals"   then "one=two=#{i}"
            when "multibyte"      then "한글#{i}"
            when "empty-slots"    then i.odd? ? "" : "abc#{i}"
            else                       raise "Unknown qualifier"
            end
    "key#{i}=#{value}"
  end
  raw = pairs.join('&')
  mixed = raw.gsub("key", "Key")
  url = "pkg:generic/project@1?#{raw}"
  case op
  when "qualifier-map"   then measure { Purl::Parser.parse_qualifiers(raw) }
  when "qualifier-limit" then measure { Purl::Parser.parse_qualifiers(raw, max_qualifiers: size) }
  when "repair-case"     then measure { Purl::Parser.parse_qualifiers(mixed, normalize_keys: true) }
  when "parse-map"       then measure { Purl::PackageURL.parse(url).qualifiers }
  when "render-map"      then measure { Purl::PackageURL.parse(url).to_s }
  else                        raise "Unknown operation"
  end
end

# Read a subset or the entire case file on standard input.
STDIN.each_line do |line|
  next if line.empty? || line.starts_with?('#')
  fields = line.split('\t')
  crc, elapsed, allocated = run_case(fields[0], fields[1], fields[2].to_i)
  if expected = fields[3]?
    raise "Result changed for #{line} (got #{crc})" unless expected.to_u32 == crc
  end
  puts "#{fields[0]}\t#{fields[1]}\t#{fields[2]}\t#{crc}\t#{elapsed.round(2)}\t#{allocated.round(2)}"
  STDOUT.flush
end
