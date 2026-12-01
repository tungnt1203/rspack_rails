# frozen_string_literal: true

require_relative "entrypoints"
require_relative "presets"

module RspackRails
  # The installer steps for presets (see Presets). Mixed into Installer, so
  # these methods can use Thor actions (say, create_file, insert_into_file).
  module PresetInstaller
    # The presets asked for with `rspack:install[react,typescript]` or RSPACK_PRESET=react,typescript.
    def requested_presets
      Presets.parse(ENV.fetch("RSPACK_PRESET", ""))
    end

    # Writes the entry point, components and tsconfig.json of the presets, then edits
    # rspack.config.mjs, package.json and the application helper. Files the app already
    # has are left as they are.
    def apply_presets(presets)
      return if presets.empty?

      say "Applying preset#{"s" if presets.size > 1}: #{presets.join(", ")}"
      Presets.files(presets).each { |path, content| create_preset_file(path, content) }
      add_preset_scripts(Presets.scripts(presets))
      return unless presets.include?("react")

      add_react_refresh_to_config
      add_react_helper
    end

    def add_preset_scripts(scripts)
      return if scripts.empty?

      update_package_json { |package| (package["scripts"] ||= {}).merge!(scripts) { |_, old, _| old } }
    end

    # An existing application.js (or .ts, .jsx, .tsx) is the entry: a second one would shadow it or be shadowed.
    def create_preset_file(path, content)
      kept = Entrypoints.main_entry(rspack_app.root) if path.start_with?("app/javascript/application.")
      kept ||= path if rspack_app.file?(path)
      return say("Keeping #{kept}", :yellow) if kept

      create_file path, content
    end

    # The packages the presets need, as add commands.
    def preset_commands(presets, package_manager)
      packages = Presets.packages(presets)
      [
        (package_manager.add_command(*packages[:dependencies]) if packages[:dependencies].any?),
        (package_manager.add_dev_command(*packages[:dev]) if packages[:dev].any?)
      ].compact
    end

    def add_react_refresh_to_config
      content = rspack_app.read("rspack.config.mjs")
      updated = content && Presets.react_config(content)
      unless updated
        return say("rspack.config.mjs has changed: add React Fast Refresh by hand (docs/guide.md#react).", :yellow)
      end
      return if updated == content

      say "Adding React Fast Refresh to rspack.config.mjs"
      rspack_app.path("rspack.config.mjs").write(updated)
    end

    # react_component "Hello", name: "World" in views.
    def add_react_helper
      helper = "app/helpers/application_helper.rb"
      content = rspack_app.read(helper)
      return unless content && !content.include?("def react_component")

      say "Adding react_component to #{helper}"
      indented = Presets.react_helper.gsub(/^(?=.)/, "  ")
      insert_into_file helper, indented, after: /^module ApplicationHelper\n/
    end
  end
end
