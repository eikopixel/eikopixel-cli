# frozen_string_literal: true

require "spec_helper"
require "stringio"

# The context architecture: GLOBAL READ-ONLY content is built once, deep-frozen
# and shared with every Ractor; CONTEXT state is per Ractor and never shared.
RSpec.describe Eikopixel do
  # A `Ractor.new` block cannot reference the enclosing example, so the classes
  # are spelled out inside the blocks rather than via `described_class`.
  # rubocop:disable RSpec/DescribedClass
  describe "GLOBAL READ-ONLY (one shareable object for every Ractor)" do
    it "shares the CLI usage text and check ids" do
      constants = Eikopixel::CLI.constants(false)

      expect(constants).to all(
        satisfy { |name| Ractor.shareable?(Eikopixel::CLI.const_get(name)) },
      )
    end

    it "shares the model vocabulary" do
      vocabularies = [Eikopixel::ColorType, Eikopixel::ColorSpace]

      expect(vocabularies).to all(
        satisfy do |vocabulary|
          names = vocabulary.constants(false)
          names.all? { |name| Ractor.shareable?(vocabulary.const_get(name)) }
        end,
      )
    end
  end

  describe "the model in a worker Ractor" do
    let(:rgba_pixels) { "\x07\x00\x00\xff\x07\x00\x00\xff".b }

    it "builds and reads an RGBA-8 surface" do
      surface = ractor_result(Ractor.new(rgba_pixels) do |pixels|
        built = Eikopixel::Surface.from_rgba8(2, 1, pixels)
        [built.width, built.height, built.stride, built.color_type,
         built.color_space, built.pixels.bytesize]
      end)

      expect(surface).to eq([2, 1, 8, :rgba8, :srgb, 8])
    end

    it "builds a palette and an indexed surface" do
      palette = ractor_result(Ractor.new do
        entries = [Eikopixel::PaletteEntry.new(10, 20, 30, 255)]
        built = Eikopixel::Surface.new(width: 2, height: 1, stride: 2,
                                       pixels: "\x00\x00".b, palette: entries,
                                       color_type: :indexed8)
        [built.palette.map(&:red), built.color_type]
      end)

      expect(palette).to eq([[10], :indexed8])
    end

    it "compares two surfaces built in the worker" do
      equal = ractor_result(Ractor.new(rgba_pixels) do |pixels|
        first = Eikopixel::Surface.from_rgba8(2, 1, pixels)
        second = Eikopixel::Surface.from_rgba8(2, 1, pixels)
        first == second
      end)

      expect(equal).to be(true)
    end

    it "reads a projection loss report" do
      report = ractor_result(Ractor.new do
        built = Eikopixel::LossReport.single("buffer too short")
        [built.faithful?, built.losses, built.to_s]
      end)

      expect(report).to eq([false, ["buffer too short"], "buffer too short"])
    end

    it "raises the loss error with its report" do
      error = ractor_result(Ractor.new do
        Eikopixel::Surface.from_rgba8(2, 1, "\x00".b)
        nil
      rescue Eikopixel::LossError => e
        [e.class.name, e.report.faithful?]
      end)

      expect(error).to eq(["Eikopixel::LossError", false])
    end
  end

  describe "the command in a worker Ractor" do
    # `Eikopixel::CLI` is autoloaded, and a worker Ractor on Ruby < 3.4 cannot
    # autoload, so the constant is touched in the main Ractor first.
    before { Eikopixel::CLI }

    it "prints the version" do
      printed = ractor_result(Ractor.new do
        out = StringIO.new
        code = Eikopixel::CLI.new(out: out,
                                  err: StringIO.new).run(["--version"])
        [code, out.string]
      end)

      expect(printed).to eq([0, "eikopixel #{Eikopixel::VERSION}\n"])
    end

    it "prints the help" do
      printed = ractor_result(Ractor.new do
        out = StringIO.new
        code = Eikopixel::CLI.new(out: out, err: StringIO.new).run(["--help"])
        [code, out.string.lines.first]
      end)

      headline = "eikopixel — validate raster streams (PNG, MNG, JNG)\n"

      expect(printed).to eq([0, headline])
    end

    it "reports an unknown command" do
      printed = ractor_result(Ractor.new do
        err = StringIO.new
        code = Eikopixel::CLI.new(out: StringIO.new, err: err).run(["bogus"])
        [code, err.string.lines.first]
      end)

      expect(printed).to eq([2, "eikopixel: unknown command 'bogus'\n"])
    end

    # The `validate` and `profiles` commands parse argv with optparse and then
    # run the eikopixel-png validator, and both of those keep module-level
    # state of their own (OptionParser::DefaultList, the ProfileManager class
    # memo, BinData's arg processor), so those two commands stay in the main
    # Ractor. What this gem owns for them is Eikopixel.load_validators: the
    # validator is loaded by the main Ractor, and a worker's own `require` is
    # skipped instead of raising Ractor::IsolationError.
    it "loads the validator for the workers" do
      expect(Eikopixel.load_validators).to be_nil

      name = ractor_result(Ractor.new do
        Eikopixel::Png::Services::ProfileManager.name
      end)
      expect(name).to eq("Eikopixel::Png::Services::ProfileManager")
    end
  end
  # rubocop:enable RSpec/DescribedClass
end
