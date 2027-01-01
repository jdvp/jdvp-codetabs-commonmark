Gem::Specification.new do |spec|
  spec.name          = "jdvp-codetabs-commonmark"
  spec.summary       = "CommonMark generator for Jekyll that adds tabbed code functionality"
  spec.version       = "2.0.0"
  spec.authors       = ["JD Porterfield"]
  spec.email         = "jd.porterfield@alumni.rice.edu"
  spec.homepage      = "https://github.com/jdvp/jdvp-codetabs-commonmark"
  spec.licenses      = ["MIT"]

  spec.files         = [
    "LICENSE",
    "lib/jdvp-codetabs-commonmark.rb",
    "assets/codeblock.css",
    "assets/codeblock.js",
    "assets/icon_copy.svg",
    "assets/icon_theme.svg"
  ]

  spec.required_ruby_version = ">= 3.2.0"

  spec.add_runtime_dependency "commonmarker", "~> 3.0"
  spec.add_runtime_dependency "rouge", ">= 3.0", "< 6.0"

  spec.add_development_dependency "jekyll", ">= 4.2", "< 5.0"
  spec.add_development_dependency "minitest", "~> 6.1"
end
