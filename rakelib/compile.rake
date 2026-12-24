# frozen_string_literal: true

require "rb_sys/extensiontask"

gemspec = if defined?(GEMSPEC)
            GEMSPEC
          else
            Gem::Specification.load(
              File.expand_path("../eikopixel.gemspec", __dir__),
            )
          end

RbSys::ExtensionTask.new("eikopixel_ruby", gemspec) do |ext|
  ext.lib_dir = "lib/eikopixel"
end
