# Changelog

All notable changes to `eikopixel` will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](http://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
