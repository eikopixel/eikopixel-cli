# frozen_string_literal: true

require "json"
require "optparse"

module Eikopixel
  # The `eikopixel` command: validate raster streams from Ruby.
  #
  # +validate+ runs the eikopixel-png conformance validator
  # (Eikopixel::Png::Services::ValidationService) over PNG, MNG and JNG files
  # and reports the checks that ran; +profiles+ lists the validation profiles
  # of Eikopixel::Png::Services::ProfileManager.
  class CLI
    EXIT_OK = 0
    EXIT_NONCONFORMANT = 1
    EXIT_ERROR = 2

    UNRECOGNIZED_SIGNATURE =
      "unrecognized file signature (not PNG, MNG or JNG)"

    USAGE = <<~TEXT
      Usage:
        eikopixel validate FILE... [--profile NAME] [--json]
        eikopixel profiles [--json]
        eikopixel --version
        eikopixel --help
    TEXT

    HELP = <<~TEXT
      eikopixel — validate raster streams (PNG, MNG, JNG)

      Usage:
        eikopixel validate FILE... [--profile NAME] [--json]
        eikopixel profiles [--json]
        eikopixel --version
        eikopixel --help

      Commands:
        validate   Validate raster files with the eikopixel-png conformance validator
        profiles   List the validation profiles

      Options:
        --profile NAME   Add the named profile's chunk policy to the checks
        --json           Emit the report as JSON
        -v, --version    Print the version
        -h, --help       Print this help

      Checks:
        signature   PNG, MNG or JNG signature recognized
        chunks      per-chunk validation: lengths, CRCs, chunk data and ordering
        sequence    header first, terminator last, image data present
        profile     named profile chunk policy: required and prohibited chunks

      Exit status:
        0  every file is conformant
        1  at least one file is nonconformant
        2  operational error: bad usage, unknown profile, unreadable file, or a
           file whose signature is not PNG, MNG or JNG
    TEXT

    CHECK_IDS = %w[signature chunks sequence].freeze

    SEQUENCE_REQUIREMENT = /
      \A(?:png|mng|jng)\.
      (?:IHDR|IEND|IDAT|MHDR|MEND|JHDR|JDAT)\.
      (?:missing|first-chunk|last-chunk)\z
    /x

    def self.start(argv, out: $stdout, err: $stderr)
      new(out: out, err: err).run(argv)
    end

    def initialize(out: $stdout, err: $stderr)
      @out = out
      @err = err
    end

    def run(argv)
      args = argv.dup
      command = args.shift
      dispatch(command, args)
    end

    private

    def dispatch(command, args)
      case command
      when nil then usage_error
      when "-h", "--help" then print_help
      when "-v", "--version" then print_version
      when "validate" then run_validate(args)
      when "profiles" then run_profiles(args)
      else unknown_command_error(command)
      end
    end

    def usage_error
      @err.puts USAGE
      EXIT_ERROR
    end

    def print_help
      @out.puts HELP
      EXIT_OK
    end

    def print_version
      @out.puts "eikopixel #{VERSION}"
      EXIT_OK
    end

    def unknown_command_error(command)
      @err.puts "eikopixel: unknown command '#{command}'"
      @err.puts USAGE
      EXIT_ERROR
    end

    # -- validate -----------------------------------------------------------

    def run_validate(args)
      options = parse_validate_options(args)
      failure = validate_option_failure(options, args)
      return failure if failure

      ensure_png_loaded
      unless valid_profile?(options[:profile])
        return unknown_profile_error(options[:profile])
      end

      reports = args.map { |file| validate_file(file, options[:profile]) }
      emit_validate(reports, json: options[:json])
      exit_code(reports)
    end

    def validate_option_failure(options, args)
      return validate_option_error(options[:error]) if options[:error]
      return print_help if options[:help]
      return no_files_error if args.empty?

      nil
    end

    def valid_profile?(profile)
      profile.nil? || profile_exists?(profile)
    end

    def parse_validate_options(args)
      options = default_validate_options
      validate_option_parser(options).parse!(args)
      options
    rescue OptionParser::ParseError => e
      options[:error] = e.message
      options
    end

    def default_validate_options
      { profile: nil, json: false, help: false, error: nil }
    end

    def validate_option_parser(options)
      OptionParser.new do |opts|
        opts.on("--profile NAME", "Named profile chunk policy") do |value|
          options[:profile] = value
        end
        opts.on("--json", "Emit the report as JSON") { options[:json] = true }
        opts.on("-h", "--help", "Print this help") { options[:help] = true }
      end
    end

    def validate_option_error(message)
      @err.puts "eikopixel validate: #{message}"
      @err.puts USAGE
      EXIT_ERROR
    end

    def no_files_error
      validate_option_error("no files given")
    end

    # The validator is loaded only on the paths that run it, so `--version`
    # and `--help` stay fast.
    #
    # `require` is a main-Ractor operation: RubyGems guards it with a
    # process-wide activation monitor that is not shareable, so on Ruby < 3.4
    # a worker Ractor raises Ractor::IsolationError instead of loading
    # anything. A worker uses the validator the main Ractor loaded already
    # (Eikopixel.load_validators).
    def ensure_png_loaded
      require "eikopixel/png" if Ractor.current.equal?(Ractor.main)
    end

    def profile_exists?(name)
      Eikopixel::Png::Services::ProfileManager.profile_exists?(name)
    end

    def unknown_profile_error(name)
      available = Eikopixel::Png::Services::ProfileManager
        .available_profiles.join(", ")
      @err.puts "eikopixel validate: unknown profile '#{name}'"
      @err.puts "available profiles: #{available}"
      EXIT_ERROR
    end

    def exit_code(reports)
      return EXIT_ERROR if reports.any? { |report| report[:error] }
      return EXIT_NONCONFORMANT if reports.any? { |report| !report[:valid] }

      EXIT_OK
    end

    def validate_file(path, profile)
      report = empty_report(path, profile)
      format = detect_file_format(path, report)
      return report if report[:error]

      report[:format] = format
      analyze_and_fill(path, profile, report)
      report
    rescue SystemCallError, IOError => e
      report.merge(error: "cannot read file: #{e.message}")
    end

    def detect_file_format(path, report)
      unless File.file?(path)
        report[:error] = "file not found: #{path}"
        return
      end

      format = detect_format(File.binread(path))
      report[:error] = UNRECOGNIZED_SIGNATURE unless format
      format
    end

    def empty_report(path, profile)
      {
        file: path, format: nil, valid: false, profile: profile,
        checks: [], diagnostics: []
      }
    end

    def detect_format(bytes)
      format = Eikopixel::Png::Readers::FormatDispatch.detect(bytes[0, 8])
      format&.name&.downcase
    end

    def analyze_and_fill(path, profile, report)
      analysis = Eikopixel::Png::Services::ValidationService.validate_file(
        path, validator_options(profile)
      )
      diagnostics = build_diagnostics(analysis)
      report[:diagnostics] = diagnostics
      report[:checks] = build_checks(diagnostics, profile)
      report[:valid] = report[:checks].all? { |check| check[:passed] }
    rescue StandardError => e
      report[:error] = "validation failed: #{e.message}"
    end

    def validator_options(profile)
      options = { quiet: true }
      options[:profile] = profile if profile
      options
    end

    def build_diagnostics(analysis)
      analysis.validation_result.errors.map do |error|
        {
          severity: error.severity.to_s,
          check: check_id_for(error),
          message: error.message.to_s,
          requirement_id: error.requirement_id,
        }.compact
      end
    end

    def check_id_for(error)
      id = error.requirement_id.to_s
      return "signature" if id.start_with?("all.signature")
      return "profile" if id.start_with?("profile.")
      return "sequence" if SEQUENCE_REQUIREMENT.match?(id)

      "chunks"
    end

    def build_checks(diagnostics, profile)
      ids = profile ? CHECK_IDS + ["profile"] : CHECK_IDS
      ids.map do |id|
        failed = diagnostics.any? do |diagnostic|
          diagnostic[:check] == id && diagnostic[:severity] == "error"
        end
        { id: id, passed: !failed }
      end
    end

    def emit_validate(reports, json:)
      if json
        @out.puts JSON.pretty_generate(
          { tool: "eikopixel", version: VERSION, results: reports },
        )
      else
        reports.each { |report| emit_report_text(report) }
      end
    end

    def emit_report_text(report)
      if report[:error]
        @out.puts error_line(report)
        return
      end

      @out.puts report_headline(report)
      visible = visible_diagnostics(report)
      visible.each { |diagnostic| emit_diagnostic_text(diagnostic) }
    end

    def error_line(report)
      format = report[:format] || "unknown"
      "#{report[:file]}: ERROR (#{format}): #{report[:error]}"
    end

    def visible_diagnostics(report)
      report[:diagnostics].reject do |diagnostic|
        diagnostic[:severity] == "info"
      end
    end

    def emit_diagnostic_text(diagnostic)
      @out.puts "  #{diagnostic[:severity]} [#{diagnostic[:check]}]: " \
                "#{diagnostic[:message]}"
    end

    def report_headline(report)
      status = report[:valid] ? "OK" : "NONCONFORMANT"
      checks = report[:checks].map { |check| check[:id] }.join(", ")
      "#{report[:file]}: #{status} (#{report[:format]}; checks: #{checks})"
    end

    # -- profiles -----------------------------------------------------------

    def run_profiles(args)
      options = parse_profiles_options(args)
      return options[:status] if options[:status]

      ensure_png_loaded
      emit_profiles(profile_rows, json: options[:json])
      EXIT_OK
    end

    def parse_profiles_options(args)
      result = { json: false, status: nil }
      args.each do |arg|
        result[:status] = profiles_option(arg, result)
        break if result[:status]
      end
      result
    end

    def profiles_option(arg, result)
      case arg
      when "-h", "--help" then print_help
      when "--json"
        result[:json] = true
        nil
      else profiles_unknown_option(arg)
      end
    end

    def profiles_unknown_option(arg)
      @err.puts "eikopixel profiles: unknown option: #{arg}"
      @err.puts USAGE
      EXIT_ERROR
    end

    def emit_profiles(profiles, json:)
      if json
        @out.puts JSON.pretty_generate({ profiles: profiles })
      else
        profiles.each { |profile| emit_profile_text(profile) }
      end
    end

    def profile_rows
      manager = Eikopixel::Png::Services::ProfileManager
      manager.available_profiles.map do |name|
        info = manager.get_profile(name)
        profile_row(name, info)
      end
    end

    def profile_row(name, info)
      {
        name: name.to_s,
        title: info[:name].to_s,
        description: info[:description].to_s,
        required_chunks: Array(info[:required_chunks]),
        optional_chunks: Array(info[:optional_chunks]),
        prohibited_chunks: Array(info[:prohibited_chunks]),
      }
    end

    def emit_profile_text(profile)
      @out.puts "#{profile[:name]} — #{profile[:title]}: " \
                "#{profile[:description]}"
      @out.puts "  required: #{profile[:required_chunks].join(' ')}"
      prohibited = if profile[:prohibited_chunks].empty?
                     "(none)"
                   else
                     profile[:prohibited_chunks].join(" ")
                   end
      @out.puts "  prohibited: #{prohibited}"
    end
  end
end
