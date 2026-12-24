# Changelog

All notable changes to `eikopixel` will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](http://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Declare the `eikopixel_ruby` extension Ractor-safe (`rb_ext_ractor_safe` in
  its init), so a worker Ractor can build and read `Eikopixel::Surface`,
  `Eikopixel::PaletteEntry` and `Eikopixel::LossReport`. The CLI's lazy
  `require` of `eikopixel-png` now runs in the main Ractor only, and
  `Eikopixel.load_validators` loads the validator for the workers.

### Added

- The Eikogram Pixel Model native bindings (magnus + rb_sys over the
  `eikopixel` Rust crate 0.1.1): `Eikopixel::Surface` (including
  `Surface.from_rgba8` and `Surface#rgba8_pixels`), `Eikopixel::ColorType`,
  `Eikopixel::ColorSpace`, `Eikopixel::PaletteEntry`, `Eikopixel::LossReport`
  and `Eikopixel::LossError`.
- Precompiled platform gems alongside the plain ruby-platform source gem.
- Updated the repository URLs to `eikopixel-ruby`.

## [0.1.0] - 2026-12-23

### Added

- The `eikopixel` command (`exe/eikopixel`): `validate FILE... [--profile NAME] [--json]`
  runs the eikopixel-png conformance validator over PNG, MNG and JNG files and
  reports the checks that ran (`signature`, `chunks`, `sequence`, and `profile`
  when a profile is selected); `profiles [--json]` lists the validation
  profiles; `--version` prints the version.
- Exit status 0 conformant, 1 nonconformant, 2 operational error.
- Depends on `eikopixel-png` (`~> 0.2.0`).
