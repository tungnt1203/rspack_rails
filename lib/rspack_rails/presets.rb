# frozen_string_literal: true

require "json"

module RspackRails
  # Starting points for `bin/rails rspack:install[typescript]` (or RSPACK_PRESET=typescript):
  # the packages, files and package.json scripts that the guide (docs/guide.md) describes
  # by hand. They only add; nothing is removed.
  module Presets
    NAMES = %w[typescript].freeze
    TEMPLATES = File.expand_path("../install/presets", __dir__)

    TSCONFIG = {
      "compilerOptions" => {
        "target" => "ES2022", "module" => "ESNext", "moduleResolution" => "Bundler",
        "lib" => %w[ES2022 DOM DOM.Iterable], "strict" => true, "noEmit" => true,
        "isolatedModules" => true, "skipLibCheck" => true,
        "paths" => { "@/*" => ["./app/javascript/*"] }
      },
      "include" => ["app/javascript"]
    }.freeze

    module_function

    # "typescript" or ["typescript"] => ["typescript"]. Raises on a name that is not a preset.
    def parse(value)
      names = Array(value).flat_map { |item| item.to_s.split(/[\s,]+/) }.reject(&:empty?).uniq
      unknown = names - NAMES
      return names if unknown.empty?

      raise Error, "Unknown preset #{unknown.join(", ")}. Presets: #{NAMES.join(", ")}"
    end

    # The development packages to add.
    def dev_packages(presets)
      presets.include?("typescript") ? %w[typescript] : []
    end

    # { "app/javascript/application.ts" => "...", "tsconfig.json" => "..." }
    def files(presets)
      return {} unless presets.include?("typescript")

      {
        "app/javascript/application.ts" => File.read(File.join(TEMPLATES, "typescript/application.ts")),
        "tsconfig.json" => "#{JSON.pretty_generate(TSCONFIG)}\n"
      }
    end

    # package.json scripts the presets add.
    def scripts(presets)
      presets.include?("typescript") ? { "typecheck" => "tsc --noEmit" } : {}
    end
  end
end
