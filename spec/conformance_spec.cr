require "./spec_helper"
require "json"

# Runs the official ECMA-427 conformance suite vendored under
# spec/fixtures/purl-spec (see the README there for how to refresh it).
#
# Each case has a `test_type`:
#   parse    - parse `input` and compare the resulting components
#   build    - construct from `input`'s components and compare `to_s`
#   validate - parse `input` and compare `to_s` against the canonical form
#
# A case with `expected_failure` must raise `Purl::Error`.

# These inputs require qualifier key repair. Five are remediation examples.
# maven-014 is marked required but contains an uppercase Y, contradicting
# ECMA-427 §5.6.6 and the required rejection cases gem-002 and rpm-002.
# Keep strict rejection under test as well as checking the repaired output.
REPAIR_KEYS = %w[gem-001 rpm-001 maven-009 maven-010 maven-013 maven-014]

private def parse_fixture(test : JSON::Any) : Purl::PackageURL
  Purl::PackageURL.parse(test["input"].as_s, normalize_qualifier_keys: REPAIR_KEYS.includes?(test["test_case_id"].as_s))
end

private def string_or_nil(value : JSON::Any?) : String?
  value.try(&.as_s?)
end

private def qualifiers_of(object : JSON::Any) : Hash(String, String)?
  hash = object["qualifiers"]?.try(&.as_h?)
  return if hash.nil? || hash.empty?
  hash.transform_values(&.as_s)
end

private def build_from(object : JSON::Any) : Purl::PackageURL
  Purl::PackageURL.new(
    string_or_nil(object["type"]?) || "",
    string_or_nil(object["namespace"]?),
    string_or_nil(object["name"]?) || "",
    string_or_nil(object["version"]?),
    qualifiers_of(object),
    string_or_nil(object["subpath"]?),
  )
end

private def components_of(purl : Purl::PackageURL)
  {purl.type, purl.namespace, purl.name, purl.version, purl.qualifiers, purl.subpath}
end

private def expected_components(object : JSON::Any)
  {
    object["type"].as_s.downcase,
    string_or_nil(object["namespace"]?),
    object["name"].as_s,
    string_or_nil(object["version"]?),
    qualifiers_of(object),
    string_or_nil(object["subpath"]?),
  }
end

describe "purl-spec conformance suite" do
  fixtures = Dir.glob(File.join(__DIR__, "fixtures", "purl-spec", "**", "*.json")).sort
  fixtures.should_not be_empty

  it "keeps each exception tied to one upstream case and its original group" do
    cases = fixtures.flat_map { |path| JSON.parse(File.read(path))["tests"].as_a }
    ids = cases.map(&.["test_case_id"].as_s)
    ids.uniq.should eq(ids)
    (REPAIR_KEYS + ["git-001"]).each do |id|
      test = cases.find! { |entry| entry["test_case_id"].as_s == id }
      test["test_group"].as_s.should eq(id == "maven-014" ? "required" : "recommended")
      if id == "git-001"
        test["expected_output"].as_s.should eq(test["input"].as_s.downcase)
        test["expected_output"].as_s.should_not eq(test["input"].as_s)
      end
    end
  end

  fixtures.each do |path|
    JSON.parse(File.read(path))["tests"].as_a.each_with_index do |test, index|
      description = test["description"].as_s
      kind = test["test_type"].as_s
      group = test["test_group"].as_s
      id = test["test_case_id"].as_s
      # The recommended git-001 lowercases a case-sensitive repository path.
      # Check the git type definition explicitly and keep its round trip.
      if id == "git-001" && group == "recommended"
        it "#{id} preserves repository case per git-definition.json" do
          parse_fixture(test).to_s.should eq(test["input"].as_s)
        end
        next
      end

      if REPAIR_KEYS.includes?(id)
        it "#{id} rejects uppercase keys in strict mode" do
          expect_raises(Purl::Error, /Invalid qualifier key/) { Purl::PackageURL.parse(test["input"].as_s) }
        end
      end

      it "#{File.basename(path)} ##{index} #{group} #{kind}: #{description}" do
        expect_failure = test["expected_failure"]?.try(&.as_bool?) || false

        if expect_failure
          expect_raises(Purl::Error) do
            case kind
            when "build" then build_from(test["input"])
            else              Purl::PackageURL.parse(test["input"].as_s)
            end
          end
          next
        end

        case kind
        when "parse"
          purl = parse_fixture(test)
          components_of(purl).should eq(expected_components(test["expected_output"]))
        when "build"
          build_from(test["input"]).to_s.should eq(test["expected_output"].as_s)
        when "validate"
          purl = parse_fixture(test)
          purl.to_s.should eq(test["expected_output"].as_s)
        else
          fail "unknown test_type #{kind.inspect}"
        end
      end
    end
  end
end

# Rebuilding from decoded getters or parsing the serialized PURL must
# preserve the normalized components of every valid PURL in the corpus.
describe "round-trips over the purl-spec corpus" do
  Dir.glob(File.join(__DIR__, "fixtures", "purl-spec", "**", "*.json")).sort.each do |path|
    JSON.parse(File.read(path))["tests"].as_a.each_with_index do |test, index|
      next if test["expected_failure"]?.try(&.as_bool?)
      kind = test["test_type"].as_s

      it "#{File.basename(path)} ##{index} #{kind}" do
        purl = kind == "build" ? build_from(test["input"]) : parse_fixture(test)
        rebuilt = Purl::PackageURL.new(purl.type, purl.namespace, purl.name, purl.version, purl.qualifiers, purl.subpath)
        rebuilt.to_s.should eq(purl.to_s)
        rebuilt.should eq(purl)
        Purl::PackageURL.parse(purl.to_s).should eq(purl)
      end
    end
  end
end
