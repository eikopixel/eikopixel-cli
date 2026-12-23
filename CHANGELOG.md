# Changelog

All notable changes to `eikopixel` will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](http://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-23

### Added

- The `eikopixel` command (`exe/eikopixel`): `validate FILE... [--profile NAME] [--json]`
  runs the eikopixel-png conformance validator over PNG, MNG and JNG files and
  reports the checks that ran (`signature`, `chunks`, `sequence`, and `profile`
  when a profile is selected); `profiles [--json]` lists the validation
  profiles; `--version` prints the version.
- Exit status 0 conformant, 1 nonconformant, 2 operational error.
- Depends on `eikopixel-png` (`~> 0.2.0`).
