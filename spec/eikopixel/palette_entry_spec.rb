# frozen_string_literal: true

require "spec_helper"

RSpec.describe Eikopixel::PaletteEntry do
  it "stores the four channels in order" do
    entry = described_class.new(10, 20, 30, 40)

    expect(entry.red).to eq(10)
    expect(entry.green).to eq(20)
    expect(entry.blue).to eq(30)
    expect(entry.alpha).to eq(40)
  end

  it "compares entries by value" do
    entry = described_class.new(1, 2, 3, 4)

    expect(entry).to eq(described_class.new(1, 2, 3, 4))
    expect(entry).not_to eq(described_class.new(1, 2, 3, 5))
    expect(entry).not_to eq([1, 2, 3, 4])
  end

  it "hashes equal entries equally" do
    first = described_class.new(1, 2, 3, 4)
    second = described_class.new(1, 2, 3, 4)

    expect(first.eql?(second)).to be(true)
    expect(first.hash).to eq(second.hash)
  end

  it "inspects its channels" do
    expect(described_class.new(1, 2, 3, 4).inspect)
      .to eq("#<Eikopixel::PaletteEntry red=1 green=2 blue=3 alpha=4>")
  end

  it "rejects channels outside 0..255 or not Integers" do
    expect { described_class.new(256, 0, 0, 255) }
      .to raise_error(ArgumentError, /red must be an Integer in 0\.\.255/)
    expect { described_class.new(0, -1, 0, 255) }
      .to raise_error(ArgumentError, /green must be an Integer in 0\.\.255/)
    expect { described_class.new(0, 0, 0, "white") }
      .to raise_error(TypeError, /alpha must be an Integer/)
  end
end
