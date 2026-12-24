# frozen_string_literal: true

require_relative "lib/eikopixel/version"

Gem::Specification.new do |spec|
  spec.name = "eikopixel"
  spec.version = Eikopixel::VERSION
  spec.platform = Gem::Platform::RUBY
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "The Eikogram Pixel Model (format-free raster surface) " \
                 "and the eikopixel command"
  spec.description = <<~HEREDOC
    The Ruby package of the Eikogram Pixel Model — the format-free raster
    super-model (Eikopixel::Surface, Eikopixel::ColorType, Eikopixel::ColorSpace,
    Eikopixel::PaletteEntry, Eikopixel::LossReport) — and the `eikopixel`
    command, which validates PNG (and MNG/JNG) files with the eikopixel-png
    conformance validator, applies named validation profiles, and reports the
    checks it ran in plain text or JSON.
  HEREDOC

  spec.homepage = "https://github.com/eikopixel/eikopixel-ruby"
  spec.license = "BSD-3-Clause"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/eikopixel/eikopixel-ruby/tree/main"
  spec.metadata["changelog_uri"] = "https://github.com/eikopixel/eikopixel-ruby/blob/main/CHANGELOG.md"
  spec.metadata["bug_tracker_uri"] = "https://github.com/eikopixel/eikopixel-ruby/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  # Rust extension (Magnus)
  spec.extensions = ["ext/eikopixel_ruby/extconf.rb"]

  spec.files = Dir.chdir(__dir__) do
    (Dir.glob("{lib,exe,ext,sig}/**/*") + %w[
      CHANGELOG.md
      LICENSE
      README.adoc
      Rakefile
      Cargo.toml
      Cargo.lock
      eikopixel.gemspec
    ]).select { |file| File.file?(file) }
  end
  # Cargo build trees are never gem content.
  spec.files.reject! { |f| f.include?("/target/") }
  spec.files.reject! { |f| f.start_with?("target/") }
  spec.files.reject! { |f| f.include?("/.rb-sys/") }
  spec.files.reject! { |f| f.start_with?(".rb-sys/") }
  # Binaries are never tracked in git; a plain `gem build` compiles the
  # extension from the Rust sources.
  spec.files.reject! { |f| f =~ /\.(dll|so|dylib|lib|bundle)\Z/ }
  spec.files.reject! do |f|
    f =~ %r{\Aext/eikopixel_ruby/(Makefile|mkmf\.log)\z}
  end
  spec.bindir = "exe"
  spec.executables = ["eikopixel"]
  spec.require_paths = ["lib"]

  spec.add_dependency "eikopixel-png", "~> 0.2.0"
  # Required to build the Rust extension
  spec.add_dependency "rb_sys", "~> 0.9.39"
end
