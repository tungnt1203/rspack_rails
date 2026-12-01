# frozen_string_literal: true

require_relative "entrypoints"
require_relative "presets"

module RspackRails
  # The installer steps for presets (see Presets). Mixed into Installer, so
  # these methods can use Thor actions (say, create_file, insert_into_file).
  module PresetInstaller
    # The presets asked for with `rspack:install[hotwire,tailwind]` or RSPACK_PRESET=hotwire,tailwind.
    def requested_presets
      Presets.parse(ENV.fetch("RSPACK_PRESET", ""))
    end

    # Writes the entry point, controllers and tsconfig.json of the presets and adds their package.json
    # scripts. Files the app already have are left as they are.
    def apply_presets(presets)
      return if presets.empty?

      say "Applying preset#{"s" if presets.size > 1}: #{presets.join(", ")}"
      Presets.files(presets).each { |path, content| create_preset_file(path, content) }
      add_preset_scripts(Presets.scripts(presets))
      add_tailwind_to_config if presets.include?("tailwind")
    end

    def add_preset_scripts(scripts)
      return if scripts.empty?

      update_package_json { |package| (package["scripts"] ||= {}).merge!(scripts) { |_, old, _| old } }
    end

    def add_tailwind_to_config
      content = rspack_app.read("rspack.config.mjs")
      updated = content && Presets.tailwind_config(content)
      unless updated
        return say("rspack.config.mjs has changed: add the @tailwindcss/webpack loader by hand " \
                   "(docs/guide.md#tailwind-css).", :yellow)
      end
      return if updated == content

      say "Adding the Tailwind CSS loader to rspack.config.mjs"
      rspack_app.path("rspack.config.mjs").write(updated)
    end

    # An existing application.js (or .ts, .jsx, .tsx) is the entry: a second one would shadow it or be shadowed.
    def create_preset_file(path, content)
      entry = path.match?(%r{\Aapp/javascript/application\.(#{Entrypoints::SCRIPT_EXTENSIONS.join("|")})\z})
      kept = Entrypoints.main_entry(rspack_app.root) if entry
      kept ||= path if rspack_app.file?(path)
      return create_file(path, content) unless kept

      say "Keeping #{kept}", :yellow
      say "Add import \"./application.css\" to #{kept}.", :yellow if entry && content.include?("./application.css")
    end

    # The commands that install what the presets need: the npm packages, and the
    # turbo-rails gem for Turbo's server side.
    def preset_commands(presets, package_manager, gemfile: rspack_app.read("Gemfile"))
      packages = Presets.packages(presets)
      [
        (package_manager.add_command(*packages[:dependencies]) if packages[:dependencies].any?),
        (package_manager.add_dev_command(*packages[:dev]) if packages[:dev].any?),
        Presets.gem_command(presets, gemfile)
      ].compact
    end
  end
end
