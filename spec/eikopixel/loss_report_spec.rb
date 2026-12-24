# frozen_string_literal: true

require "spec_helper"

RSpec.describe Eikopixel::LossReport do
  describe ".new" do
    it "is the empty, faithful report" do
      report = described_class.new

      expect(report).to be_a(described_class)
      expect(report.faithful?).to be(true)
      expect(report.losses).to eq([])
      expect(report.to_s).to eq("no loss")
      expect(report.inspect).to eq("#<Eikopixel::LossReport faithful>")
    end
  end

  describe ".single" do
    it "builds a one-loss report" do
      report = described_class.single("buffer too short")

      expect(report.faithful?).to be(false)
      expect(report.losses).to eq(["buffer too short"])
      expect(report.to_s).to eq("buffer too short")
    end

    it "accepts a Symbol message" do
      expect(described_class.single(:empty).losses).to eq(["empty"])
    end

    it "rejects a message that is neither String nor Symbol" do
      expect { described_class.single(42) }
        .to raise_error(TypeError, /loss must be a String or Symbol/)
    end
  end

  describe "#push" do
    it "appends one loss message in order" do
      report = described_class.single("first")

      expect(report.push("second")).to be_nil
      expect(report.losses).to eq(%w[first second])
      expect(report.to_s).to eq("first; second")
    end
  end

  describe "#into_losses" do
    it "returns the recorded loss messages" do
      report = described_class.single("first")
      report.push("second")

      expect(report.into_losses).to eq(%w[first second])
    end
  end

  describe "#==" do
    it "compares the loss messages by value" do
      report = described_class.single("a")

      expect(report).to eq(described_class.single("a"))
      expect(report).not_to eq(described_class.single("b"))
      expect(described_class.new).not_to eq("no loss")
    end

    it "hashes equal reports equally" do
      first = described_class.single("a")
      second = described_class.single("a")

      expect(first.eql?(second)).to be(true)
      expect(first.hash).to eq(second.hash)
    end
  end

  describe "#inspect" do
    it "summarises the recorded losses" do
      report = described_class.single("first")
      report.push("second")

      expect(report.inspect).to eq("#<Eikopixel::LossReport [first; second]>")
    end
  end

  describe "interoperation with Surface" do
    it "is carried by the LossError raised from Surface.from_rgba8" do
      error = nil
      begin
        Eikopixel::Surface.from_rgba8(2, 2, [0] * 4)
      rescue Eikopixel::LossError => e
        error = e
      end

      expect(error).to be_a(Eikopixel::LossError)
      expect(error.report).to be_a(described_class)
      expect(error.report.losses.first).to include("expects 16 bytes")
    end
  end
end
