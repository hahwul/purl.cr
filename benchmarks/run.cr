require "../src/purl"
require "digest/crc32"

# Measure the operation only. Keep the result live and verify it outside the loop.
private def measure(&)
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
