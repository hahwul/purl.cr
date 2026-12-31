require "./spec_helper"

describe Purl::Parser do
  it "decodes multi-segment fields once, preserving a literal percent escape" do
    url = Purl::PackageURL.parse("pkg:generic/a%20b/%252f/%C3%A9/name@1#dir%20a/%252F/%EC%9D%BC")
    url.namespace.should eq("a b/%2f/é")
    url.subpath.should eq("dir a/%2F/일")
    Purl::PackageURL.parse(url.to_s).should eq(url)
  end

  it "reports each invalid segment and preserves the first error" do
    ["%2f", "%2F"].each do |escape|
      expect_raises(Purl::Error, "Invalid namespace: segment 'bad#{escape}' contains an encoded slash") do
        Purl::PackageURL.parse("pkg:generic/a%20b/bad#{escape}/%zz/name")
      end
    end
    expect_raises(Purl::Error, "Invalid percent-encoding in \"%zz\"") do
      Purl::PackageURL.parse("pkg:generic/name#valid%20a/%zz/end")
    end
    Purl::PackageURL.parse?("pkg:generic/a%C3/%A9/name").should be_nil
  end
end
