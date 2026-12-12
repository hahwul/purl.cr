require "./spec_helper"

describe Purl::PackageURL do
  it "round-trips decoded UTF-8 data, delimiters and literal escapes with a fixed seed" do
    random = Random.new(427)
    tokens = ["a", "Z", "0", "한", "é", "🧩", " ", "+", "@", "/", "?", "#", "=", "&", "%", "%2F"]
    256.times do
      parts = Array.new(3) { "x" + Array.new(12) { tokens.sample(random) }.join }
      name, version, value = parts
      purl = Purl::PackageURL.new("generic", "org", name, version, {"z" => value, "a" => "1"})
      canonical = purl.to_s
      decoded = Purl::PackageURL.parse(canonical)
      decoded.name.should eq(name.strip('/'))
      decoded.version.should eq(version)
      decoded.qualifiers.should eq({"a" => "1", "z" => value})
      decoded.to_s.should eq(canonical)
    end
  end

  it "rejects invalid UTF-8 in both qualifier keys and values" do
    [{"key\xFF" => "ok"}, {"key" => "bad\xFF"}].each do |qualifiers|
      expect_raises(Purl::Error, /UTF-8/) do
        Purl::PackageURL.new("generic", nil, "example", qualifiers: qualifiers)
      end
    end
  end
end
