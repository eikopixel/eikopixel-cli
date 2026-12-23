# frozen_string_literal: true

require "spec_helper"
require "json"
require "stringio"
require "tmpdir"

RSpec.describe Eikopixel::CLI do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }
  let(:fixture) { File.expand_path("../fixtures/valid.png", __dir__) }

  def run(*args)
    described_class.start(args, out: out, err: err)
  end

  def corrupt_fixture(dir)
    bytes = File.binread(fixture)
    bytes.setbyte(bytes.bytesize - 1, bytes.getbyte(bytes.bytesize - 1) ^ 0xff)
    path = File.join(dir, "corrupt.png")
    File.binwrite(path, bytes)
    path
  end

  describe "--version" do
    it "prints the name and version" do
      expect(run("--version")).to eq(0)
      expect(out.string.strip).to eq("eikopixel #{Eikopixel::VERSION}")
    end
  end

  describe "--help" do
    it "prints usage and exits zero" do
      expect(run("--help")).to eq(0)
      expect(out.string).to include("eikopixel validate FILE...")
    end
  end

  describe "no command" do
    it "prints usage to stderr and exits 2" do
      expect(run).to eq(2)
      expect(err.string).to include("Usage")
    end
  end

  describe "unknown command" do
    it "names the command and exits 2" do
      expect(run("frobnicate")).to eq(2)
      expect(err.string).to include("unknown command 'frobnicate'")
    end
  end

  describe "validate" do
    it "passes a valid PNG and reports the checks that ran" do
      expect(run("validate", fixture)).to eq(0)
      expect(out.string).to include(
        "OK (png; checks: signature, chunks, sequence)",
      )
    end

    it "fails a corrupt PNG with exit 1" do
      Dir.mktmpdir do |dir|
        expect(run("validate", corrupt_fixture(dir))).to eq(1)
      end
      expect(out.string).to include("NONCONFORMANT (png;")
      expect(out.string).to include("error [chunks]:")
    end

    it "emits a JSON report with checks and validity" do
      expect(run("validate", fixture, "--json")).to eq(0)
      document = JSON.parse(out.string)
      result = document["results"][0]
      expect(result["valid"]).to be(true)
      expect(result["format"]).to eq("png")
      expect(result["checks"].map { |check| check["id"] })
        .to eq(%w[signature chunks sequence])
    end

    it "reports a missing file as an operational error with exit 2" do
      expect(run("validate", "/no/such/file.png")).to eq(2)
      expect(out.string).to include("ERROR")
    end

    it "reports unrecognized bytes as an operational error with exit 2" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "not-an-image.bin")
        File.binwrite(path, "hello, not an image")
        expect(run("validate", path)).to eq(2)
      end
      expect(out.string).to include("unrecognized file signature")
    end

    it "applies a named profile and reports its check" do
      expect(run("validate", fixture, "--profile", "web")).to eq(0)
      expect(out.string).to include(
        "checks: signature, chunks, sequence, profile",
      )
    end

    it "fails when the profile's required chunk is missing" do
      expect(run("validate", fixture, "--profile", "print")).to eq(1)
      expect(out.string).to include("NONCONFORMANT")
      expect(out.string).to include("Missing required chunk: pHYs")
    end

    it "rejects an unknown profile with exit 2" do
      expect(run("validate", fixture, "--profile", "nope")).to eq(2)
      expect(err.string).to include("unknown profile 'nope'")
      expect(err.string).to include("available profiles:")
    end

    it "rejects an unknown option with exit 2" do
      expect(run("validate", "--nope", fixture)).to eq(2)
      expect(err.string).to include("invalid option")
    end

    it "rejects an empty file list with exit 2" do
      expect(run("validate")).to eq(2)
      expect(err.string).to include("no files given")
    end
  end

  describe "profiles" do
    it "lists the available profiles" do
      expect(run("profiles")).to eq(0)
      %w[archive default minimal print strict web].each do |name|
        expect(out.string).to include("#{name} — ")
      end
    end

    it "emits the profiles as JSON" do
      expect(run("profiles", "--json")).to eq(0)
      document = JSON.parse(out.string)
      names = document["profiles"].map { |profile| profile["name"] }
      expect(names).to include("minimal", "strict", "web")
      minimal = document["profiles"].find do |profile|
        profile["name"] == "minimal"
      end
      expect(minimal["required_chunks"]).to eq(%w[IHDR IDAT IEND])
    end
  end
end
