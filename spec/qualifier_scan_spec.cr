require "./spec_helper"

describe Purl::Parser do
  it "keeps embedded equals, Unicode and empty values in their proper segments" do
    raw = "&&k=한글&empty=&b.c=a=b=c&&v_1=%26%3D&"
    Purl::Parser.parse_qualifiers(raw, max_qualifiers: 3).should eq({"k" => "한글", "b.c" => "a=b=c", "v_1" => "&="})
    Purl::Parser.parse_qualifiers("&&a=&&", max_qualifiers: 0).should be_nil
    expect_raises(Purl::Error, "Invalid qualifier 'bad'") { Purl::Parser.parse_qualifiers("valid=ok&bad&x=y") }
  end

  it "matches the key pattern at every ASCII boundary" do
    128.times do |i|
      [i.chr.to_s, "a#{i.chr}"].each do |key|
        Purl::PackageURL.valid_qualifier_key?(key).should eq(Purl::PackageURL::QUALIFIER_KEY_PATTERN.matches?(key))
      end
    end
    Purl::PackageURL.valid_qualifier_key?("aé").should be_false
  end
end
