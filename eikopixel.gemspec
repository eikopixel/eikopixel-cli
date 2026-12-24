# frozen_string_literal: true

require_relative "lib/eikopixel/version"

Gem::Specification.new do |spec|
  spec.name = "eikopixel"
  spec.version = Eikopixel::VERSION
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "The eikopixel command: validate raster streams from Ruby"
  spec.description = <<~HEREDOC
    The eikopixel umbrella gem for the eikopixel raster family. It provides
    the `eikopixel` command, which validates PNG (and MNG/JNG) files with the
    eikopixel-png conformance validator, applies named validation profiles,
    and reports the checks it ran in plain text or JSON.
  HEREDOC

  spec.homepage = "https://github.com/eikopixel/eikopixel-cli-ruby"
  spec.license = "BSD-3-Clause"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/eikopixel/eikopixel-cli-ruby/tree/main"
  spec.metadata["changelog_uri"] = "https://github.com/eikopixel/eikopixel-cli-ruby/blob/main/CHANGELOG.md"
  spec.metadata["bug_tracker_uri"] = "https://github.com/eikopixel/eikopixel-cli-ruby/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject do |file|
      file == __FILE__ || file.start_with?("spec/", "test/", "bin/", ".github/")
    end
  end
  spec.bindir = "exe"
  spec.executables = ["eikopixel"]
  spec.require_paths = ["lib"]

  spec.add_dependency "eikopixel-png", "~> 0.2.0"
end
