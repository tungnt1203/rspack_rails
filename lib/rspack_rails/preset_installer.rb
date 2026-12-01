# frozen_string_literal: true

require_relative "entrypoints"
require_relative "presets"

module RspackRails
  # The installer steps for presets (see Presets). Mixed into Installer, so
  # these methods can use Thor actions (say, create_file, insert_into_file).
  module PresetInstaller
    # The presets asked for with `rspack:install[typescript]` or RSPACK_PRESET=typescript.
    def requested_presets
      Presets.parse(ENV.fetch("RSPACK_PRESET", ""))
    end

    # Writes the entry point and tsconfig.json of the presets and adds their package.json
    # scripts. Files the app already have are left as they are.
    def apply_presets(presets)
      return if presets.empty?

      say "Applying preset#{"s" if presets.size > 1}: #{presets.join(", ")}"
      Presets.files(presets).each { |path, content| create_preset_file(path, content) }
      add_preset_scripts(Presets.scripts(presets))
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

    # The packages the presets need, as an add command.
    def preset_commands(presets, package_manager)
      dev = Presets.dev_packages(presets)
      dev.any? ? [package_manager.add_dev_command(*dev)] : []
    end
  end
end
