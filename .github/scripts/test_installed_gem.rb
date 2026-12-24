#!/usr/bin/env ruby
# frozen_string_literal: true

# Installed-gem smoke test: runs AFTER `gem install pkg/eikopixel-*.gem`
# (never from the source tree). Verifies the native extension loads and the
# Eikogram Pixel Model surface constructs, reads pixels, and reports losses.

require "eikopixel"

pixels = "\x07\x00\x00\xff\x07\x00\x00\xff".b
surface = Eikopixel::Surface.from_rgba8(2, 1, pixels)
abort "FAIL: expected width 2, got #{surface.width}" unless surface.width == 2
abort "FAIL: expected height 1, got #{surface.height}" unless surface.height == 1
abort "FAIL: expected stride 8, got #{surface.stride}" unless surface.stride == 8
abort "FAIL: expected color type :rgba8" unless surface.color_type == :rgba8
abort "FAIL: expected color space :srgb" unless surface.color_space == :srgb
abort "FAIL: expected rgba8 pixels" unless surface.rgba8_pixels == pixels

begin
  Eikopixel::Surface.from_rgba8(2, 2, [0] * 4)
  abort "FAIL: expected Eikopixel::LossError"
rescue Eikopixel::LossError => e
  abort "FAIL: expected loss report" unless e.report.faithful? == false
  abort "FAIL: expected message" unless e.message.include?("expects 16 bytes")
end

puts "PASS: eikopixel #{Eikopixel::VERSION} native extension loaded " \
     "(#{surface.width}x#{surface.height} #{surface.color_type})"
