# frozen_string_literal: true

require "spec_helper"

RSpec.describe Eikopixel::Surface do
  let(:rgba_pixels) { "\x07\x00\x00\xff\x07\x00\x00\xff".b }
  let(:palette) do
    [
      Eikopixel::PaletteEntry.new(10, 20, 30, 255),
      Eikopixel::PaletteEntry.new(40, 50, 60, 128),
    ]
  end

  describe ".from_rgba8" do
    it "builds a tightly packed RGBA-8 surface" do
      surface = described_class.from_rgba8(2, 1, rgba_pixels)

      expect(surface).to be_a(described_class)
      expect(surface.width).to eq(2)
      expect(surface.height).to eq(1)
      expect(surface.stride).to eq(8)
      expect(surface.pixels).to eq(rgba_pixels)
    end

    it "sets the color type and color space of a decoded surface" do
      surface = described_class.from_rgba8(2, 1, rgba_pixels)

      expect(surface.color_type).to eq(:rgba8)
      expect(surface.color_space).to eq(:srgb)
      expect(surface.palette).to eq([])
    end

    it "returns the pixel buffer as an ASCII-8BIT String" do
      surface = described_class.from_rgba8(2, 1, rgba_pixels)

      expect(surface.pixels.encoding).to eq(Encoding::BINARY)
      expect(surface.rgba8_pixels).to eq(rgba_pixels)
      expect(surface.rgba8_pixels.encoding).to eq(Encoding::BINARY)
    end

    it "accepts the pixel buffer as an Array of byte Integers" do
      surface = described_class.from_rgba8(1, 1, [1, 2, 3, 4])

      expect(surface.pixels).to eq("\x01\x02\x03\x04".b)
      expect(surface.rgba8_pixels).to eq("\x01\x02\x03\x04".b)
    end

    it "raises LossError carrying the report when the buffer is short" do
      expect { described_class.from_rgba8(2, 2, [0] * 4) }
        .to raise_error(Eikopixel::LossError) do |error|
          expect(error.report).to be_a(Eikopixel::LossReport)
          expect(error.report.faithful?).to be(false)
          expect(error.report.losses)
            .to eq(["RGBA-8 surface of 2x2 expects 16 bytes, got 4"])
          expect(error.message).to eq(error.report.to_s)
        end
    end

    it "rejects negative extents and out-of-range pixel values" do
      expect { described_class.from_rgba8(-1, 1, []) }
        .to raise_error(
          ArgumentError, /width must be an Integer in 0\.\.4294967295/
        )
      expect { described_class.from_rgba8(1, 1, [256, 0, 0, 0]) }
        .to raise_error(
          ArgumentError, /pixels must contain Integers in 0\.\.255/
        )
    end
  end

  describe ".new" do
    it "builds a surface from its fields" do
      surface = described_class.new(
        width: 2, height: 1, stride: 2, pixels: "\x00\x01".b,
        color_type: :indexed8, color_space: :unspecified
      )

      expect(surface.width).to eq(2)
      expect(surface.height).to eq(1)
      expect(surface.stride).to eq(2)
      expect(surface.pixels).to eq("\x00\x01".b)
      expect(surface.color_type).to eq(:indexed8)
    end

    it "keeps the palette entries in order" do
      surface = described_class.new(
        width: 2,
        height: 1,
        stride: 2,
        pixels: "\x00\x01".b,
        palette: palette,
      )

      expect(surface.palette).to eq(palette)
      expect(surface.palette.first).to be_a(Eikopixel::PaletteEntry)
    end

    it "defaults to an empty palette, :rgba8 and :srgb" do
      surface = described_class.new(
        width: 1,
        height: 1,
        stride: 4,
        pixels: "\x00" * 4,
      )

      expect(surface.palette).to eq([])
      expect(surface.color_type).to eq(:rgba8)
      expect(surface.color_space).to eq(:srgb)
    end

    it "accepts the Rust variant names as Strings" do
      surface = described_class.new(
        width: 1, height: 1, stride: 1, pixels: "\x00".b,
        color_type: "GrayAlpha8", color_space: "Srgb"
      )

      expect(surface.color_type).to eq(:gray_alpha8)
      expect(surface.color_space).to eq(:srgb)
    end

    it "rejects an unknown color type or color space" do
      expect do
        described_class.new(width: 1, height: 1, stride: 1, pixels: "",
                            color_type: :cmyk)
      end.to raise_error(ArgumentError, /unknown color_type "cmyk"/)
      expect do
        described_class.new(width: 1, height: 1, stride: 1, pixels: "",
                            color_space: :adobe)
      end.to raise_error(ArgumentError, /unknown color_space "adobe"/)
    end

    it "rejects a palette element that is not a PaletteEntry" do
      expect do
        described_class.new(width: 1, height: 1, stride: 1, pixels: "",
                            palette: [[1, 2, 3, 4]])
      end.to raise_error(TypeError,
                         /palette\[0\] must be a Eikopixel::PaletteEntry/)
    end

    it "rejects missing keywords and malformed field values" do
      expect { described_class.new(width: 1) }
        .to raise_error(ArgumentError, /missing keyword/)
      expect do
        described_class.new(width: -1, height: 1, stride: 1, pixels: "")
      end.to raise_error(ArgumentError, /width must be an Integer/)
      expect do
        described_class.new(width: 1, height: 1, stride: -1, pixels: "")
      end.to raise_error(ArgumentError, /stride must be a non-negative Integer/)
    end
  end

  describe "#rgba8_pixels" do
    it "raises LossError when the surface is not RGBA-8" do
      surface = described_class.new(
        width: 1, height: 1, stride: 1, pixels: "\x00".b, color_type: :gray8,
      )

      expect { surface.rgba8_pixels }
        .to raise_error(Eikopixel::LossError) do |error|
          expect(error.report.losses)
            .to eq(["surface colour type Gray8 is not RGBA-8"])
        end
    end

    it "raises LossError when the stride does not match the row width" do
      surface = described_class.new(
        width: 1, height: 1, stride: 5, pixels: "\x00" * 5,
      )

      expect { surface.rgba8_pixels }
        .to raise_error(Eikopixel::LossError,
                        /stride 5 does not match row width 4/)
    end

    it "raises LossError when the pixel buffer does not match the extent" do
      surface = described_class.new(
        width: 1, height: 2, stride: 4, pixels: "\x00" * 4,
      )

      expect { surface.rgba8_pixels }
        .to raise_error(Eikopixel::LossError, /expects 8 bytes, got 4/)
    end
  end

  describe "#==" do
    it "compares surfaces by value" do
      surface = described_class.from_rgba8(2, 1, rgba_pixels)

      expect(surface).to eq(described_class.from_rgba8(2, 1, rgba_pixels))
      expect(surface)
        .not_to eq(described_class.from_rgba8(1, 1, rgba_pixels[0, 4]))
      expect(surface).not_to eq("not a surface")
    end

    it "distinguishes palette, color type and color space" do
      base = { width: 1, height: 1, stride: 1, pixels: "\x00".b }
      entry = Eikopixel::PaletteEntry.new(0, 0, 0, 255)

      expect(described_class.new(**base, color_type: :gray8))
        .not_to eq(described_class.new(**base, color_type: :rgb8))
      expect(described_class.new(**base, color_space: :unspecified))
        .not_to eq(described_class.new(**base, color_space: :srgb))
      expect(described_class.new(**base, palette: [entry]))
        .not_to eq(described_class.new(**base, palette: []))
    end

    it "hashes equal surfaces equally" do
      first = described_class.from_rgba8(2, 1, rgba_pixels)
      second = described_class.from_rgba8(2, 1, rgba_pixels)

      expect(first.eql?(second)).to be(true)
      expect(first.hash).to eq(second.hash)
    end
  end

  describe "#inspect" do
    it "reports the extent, stride, color type and color space" do
      expect(described_class.from_rgba8(2, 1, rgba_pixels).inspect)
        .to eq("#<Eikopixel::Surface width=2 height=1 stride=8 " \
               "color_type=rgba8 color_space=srgb>")
    end
  end

  describe "color type and color space constants" do
    it "names every ColorType variant as a Symbol" do
      expect(Eikopixel::ColorType::RGBA8).to eq(:rgba8)
      expect(Eikopixel::ColorType::RGB8).to eq(:rgb8)
      expect(Eikopixel::ColorType::INDEXED8).to eq(:indexed8)
      expect(Eikopixel::ColorType::GRAY8).to eq(:gray8)
      expect(Eikopixel::ColorType::GRAY_ALPHA8).to eq(:gray_alpha8)
    end

    it "names every ColorSpace variant as a Symbol" do
      expect(Eikopixel::ColorSpace::SRGB).to eq(:srgb)
      expect(Eikopixel::ColorSpace::UNSPECIFIED).to eq(:unspecified)
    end

    it "accepts every ColorType symbol in Surface.new" do
      %i[rgba8 rgb8 indexed8 gray8 gray_alpha8].each do |color_type|
        surface = described_class.new(
          width: 1, height: 1, stride: 1, pixels: "\x00".b,
          color_type: color_type
        )
        expect(surface.color_type).to eq(color_type)
      end
    end
  end
end
