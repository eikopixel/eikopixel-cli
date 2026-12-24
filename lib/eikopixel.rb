# frozen_string_literal: true

require "eikopixel/version"
require "eikopixel/loss_error"

# The native extension defines Eikopixel::Surface, Eikopixel::PaletteEntry,
# Eikopixel::LossReport, Eikopixel::ColorType and Eikopixel::ColorSpace.
# Platform gems carry one precompiled extension per Ruby ABI under
# lib/eikopixel/<major>.<minor>/; a source checkout has it at
# lib/eikopixel/eikopixel_ruby.
ruby_abi = RUBY_VERSION.split(".").take(2).join(".")
begin
  require "eikopixel/#{ruby_abi}/eikopixel_ruby"
rescue LoadError
  require "eikopixel/eikopixel_ruby"
end

# The Eikogram Pixel Model (the format-free raster surface) and the
# `eikopixel` command for the eikopixel raster family.
#
# The raster super-model is the native binding to the `eikopixel` Rust crate:
#
#   pixels = "\x07\x00\x00\xff\x07\x00\x00\xff".b
#   surface = Eikopixel::Surface.from_rgba8(2, 1, pixels)
#   surface.width        # => 2
#   surface.height       # => 1
#   surface.stride       # => 8
#   surface.pixels       # => the row-major pixel bytes (ASCII-8BIT)
#   surface.palette      # => Array of Eikopixel::PaletteEntry
#   surface.color_type   # => :rgba8 (Eikopixel::ColorType::RGBA8)
#   surface.color_space  # => :srgb (Eikopixel::ColorSpace::SRGB)
#   surface.rgba8_pixels # => the tightly packed RGBA-8 bytes
#
# A surface that cannot be built, or whose pixels cannot be read as RGBA-8,
# raises Eikopixel::LossError carrying the Eikopixel::LossReport
# (#faithful?, #losses, #push).
#
# The `eikopixel` command validates PNG, MNG and JNG streams through the
# eikopixel-png gem:
#
#   eikopixel validate FILE... [--profile NAME] [--json]
#   eikopixel profiles [--json]
#   eikopixel --version
module Eikopixel
  autoload :CLI, "eikopixel/cli"
end
