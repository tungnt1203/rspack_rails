# frozen_string_literal: true

require "json"

module RspackRails
  # Starting points for `bin/rails rspack:install[react]` (or RSPACK_PRESET=react,typescript):
  # the packages, the entry point and the edits to rspack.config.mjs that the guide
  # (docs/guide.md) describes by hand. They only add; nothing is removed.
  module Presets
    NAMES = %w[react typescript].freeze
    TEMPLATES = File.expand_path("../install/presets", __dir__)

    REACT_IMPORT = %(import { ReactRefreshRspackPlugin } from "@rspack/plugin-react-refresh";)
    CONFIG_ANCHORS = {
      import: %(import { defineConfig } from "@rspack/cli";),
      swc: %(react: { runtime: "automatic", development: !isProduction }),
      plugins: "plugins: [imagesPlugin(), manifestPlugin()],"
    }.freeze

    module_function

    # "react,typescript" or ["react", "typescript"] => ["react", "typescript"]. Raises on a name
    # that is not a preset.
    def parse(value)
      names = Array(value).flat_map { |item| item.to_s.split(/[\s,]+/) }.reject(&:empty?).uniq
      unknown = names - NAMES
      return names if unknown.empty?

      raise Error, "Unknown preset #{unknown.join(", ")}. Presets: #{NAMES.join(", ")}"
    end

    # { dependencies: [...], dev: [...] }, the packages to add.
    def packages(presets)
      dependencies = []
      dev = []
      if presets.include?("react")
        dependencies += %w[react react-dom]
        dev += %w[@rspack/plugin-react-refresh react-refresh]
      end
      dev << "typescript" if presets.include?("typescript")
      dev += %w[@types/react @types/react-dom] if presets.include?("typescript") && presets.include?("react")
      { dependencies: dependencies, dev: dev }
    end

    # { "app/javascript/application.tsx" => "...", ... }
    def files(presets)
      react = presets.include?("react")
      typescript = presets.include?("typescript")
      extension = typescript ? "tsx" : "jsx"
      files = {}
      files["app/javascript/application.#{extension}"] = template("react/application.#{extension}") if react
      files["app/javascript/components/Hello.#{extension}"] = template("react/Hello.#{extension}") if react
      files["app/javascript/application.ts"] = template("typescript/application.ts") if typescript && !react
      files["tsconfig.json"] = tsconfig(react: react) if typescript
      files
    end

    # The source of the React helper that `react_component` in views calls.
    def react_helper
      template("react/react_component.rb.txt")
    end

    def template(name)
      File.read(File.join(TEMPLATES, name))
    end

    def tsconfig(react:)
      options = {
        "target" => "ES2022", "module" => "ESNext", "moduleResolution" => "Bundler",
        "lib" => %w[ES2022 DOM DOM.Iterable], "strict" => true, "noEmit" => true,
        "isolatedModules" => true, "skipLibCheck" => true,
        "paths" => { "@/*" => ["./app/javascript/*"] }
      }
      options["jsx"] = "react-jsx" if react
      "#{JSON.pretty_generate("compilerOptions" => options, "include" => ["app/javascript"])}\n"
    end

    # package.json scripts the presets add.
    def scripts(presets)
      presets.include?("typescript") ? { "typecheck" => "tsc --noEmit" } : {}
    end

    # rspack.config.mjs with React Fast Refresh added, or nil when the file no longer has the
    # lines the generated config has (it is yours to edit): add them by hand, as the guide shows.
    def react_config(content)
      return content if content.include?("ReactRefreshRspackPlugin")
      return unless CONFIG_ANCHORS.values.all? { |anchor| content.include?(anchor) }

      plugins = "plugins: [isDevServer && new ReactRefreshRspackPlugin(), " \
                "imagesPlugin(), manifestPlugin()],"
      content.sub(CONFIG_ANCHORS[:import]) { |anchor| "#{anchor}\n#{REACT_IMPORT}" }
             .sub(CONFIG_ANCHORS[:swc]) { |anchor| anchor.sub(" }", ", refresh: isDevServer }") }
             .sub(CONFIG_ANCHORS[:plugins]) { plugins }
    end
  end
end
