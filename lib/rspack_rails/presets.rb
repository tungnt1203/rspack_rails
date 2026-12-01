# frozen_string_literal: true

require "json"

module RspackRails
  # Starting points for `bin/rails rspack:install[hotwire,typescript]` (or
  # RSPACK_PRESET=hotwire,typescript): the packages, files and package.json scripts that
  # the guide (docs/guide.md) describes by hand. They only add; nothing is removed.
  module Presets
    NAMES = %w[typescript hotwire].freeze
    TEMPLATES = File.expand_path("../install", __dir__)
    HOTWIRE_PACKAGES = %w[@hotwired/turbo-rails @hotwired/stimulus].freeze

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

    # "hotwire,typescript" or ["hotwire", "typescript"] => ["hotwire", "typescript"]. Raises on a
    # name that is not a preset.
    def parse(value)
      names = Array(value).flat_map { |item| item.to_s.split(/[\s,]+/) }.reject(&:empty?).uniq
      unknown = names - NAMES
      return names if unknown.empty?

      raise Error, "Unknown preset #{unknown.join(", ")}. Presets: #{NAMES.join(", ")}"
    end

    # { dependencies: [...], dev: [...] }, the packages to add.
    def packages(presets)
      {
        dependencies: presets.include?("hotwire") ? HOTWIRE_PACKAGES : [],
        dev: presets.include?("typescript") ? %w[typescript] : []
      }
    end

    # { "app/javascript/application.ts" => "...", "tsconfig.json" => "..." }
    def files(presets)
      typescript = presets.include?("typescript")
      extension = typescript ? "ts" : "js"
      files = presets.include?("hotwire") ? hotwire_files(extension) : {}
      return files unless typescript

      files["app/javascript/application.ts"] ||= template("presets/typescript/application.ts")
      files.merge("tsconfig.json" => "#{JSON.pretty_generate(TSCONFIG)}\n")
    end

    # Turbo and Stimulus: the entry, the Stimulus application, the index that registers
    # every controller, and one controller to start from.
    def hotwire_files(extension)
      controllers = "app/javascript/controllers"
      {
        "app/javascript/application.#{extension}" => template("presets/hotwire/entry.js"),
        "#{controllers}/application.#{extension}" => template("presets/hotwire/controllers_application.js"),
        "#{controllers}/index.js" => template("controllers_index.js"),
        "#{controllers}/hello_controller.#{extension}" => template("presets/hotwire/hello_controller.#{extension}")
      }
    end

    def template(name)
      File.read(File.join(TEMPLATES, name))
    end

    # package.json scripts the presets add.
    def scripts(presets)
      presets.include?("typescript") ? { "typecheck" => "tsc --noEmit" } : {}
    end

    # The shell command that adds the turbo-rails gem (Turbo Streams and Frames helpers,
    # the turbo_stream format), or nil when the Gemfile has it or the preset is not used.
    def gem_command(presets, gemfile)
      return unless presets.include?("hotwire")
      return if gemfile.to_s.match?(/^\s*gem\s+["']turbo-rails["']/)

      "bundle add turbo-rails"
    end
  end
end
