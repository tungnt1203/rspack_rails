# frozen_string_literal: true

require "json"
require_relative "app"
require_relative "containers"
require_relative "layout_installer"
require_relative "migration"
require_relative "preset_installer"
require_relative "rspack_version"
require_relative "webpacker"

module RspackRails
  # Shared steps for the Rails application templates in lib/install. Each
  # template runs inside a Rails generator and does `extend RspackRails::Installer`,
  # so these methods can use Thor actions (say, gsub_file, insert_into_file).
  module Installer
    include LayoutInstaller
    include PresetInstaller

    TEMPLATES = File.expand_path("../install", __dir__)

    # Runs lib/install/<name>.rb as an application template (bin/rails app:template).
    def self.run(name, task: "rspack:install:#{name}")
      template = File.join(TEMPLATES, "#{name}.rb")
      system(RbConfig.ruby, "./bin/rails", "app:template", "LOCATION=#{template}") ||
        raise(Error, "#{task} failed")
    end

    # The app being installed into. Its file access does not depend on the
    # current directory.
    def rspack_app
      App.new(destination_root)
    end

    # Stops before any file is edited when the package manager is not installed,
    # instead of failing half way at the dependency step.
    def ensure_package_manager!(package_manager)
      return if package_manager.available?

      say "#{package_manager.name} was not found on PATH (#{package_manager.detected_from}). " \
          "Install it and run this task again. Nothing was changed.", :red
      exit 1
    end

    # Stops before any file is edited on an app that bundles JavaScript with importmap-rails or
    # jsbundling-rails: its entry and controllers import through importmap (`@hotwired/turbo-rails`,
    # `@hotwired/stimulus-loading`), which Rspack cannot resolve, so the build would fail.
    # `rspack:migrate` moves such an app; it sets @rspack_migrating before it runs the install steps.
    def ensure_not_importmap!
      source = Migration.new(destination_root).source
      return if @rspack_migrating || !%i[importmap jsbundling].include?(source)

      name = source == :importmap ? "importmap-rails" : "jsbundling-rails"
      say "This app uses #{name}. rspack:install would leave its JavaScript importing through #{name}, " \
          "and the build would fail. Run `bin/rails rspack:migrate` instead (commit first). Nothing was changed.", :red
      exit 1
    end

    # Warns, and changes nothing, when Webpacker or Shakapacker is still in the app:
    # its packs are not built and its helpers no longer exist.
    def warn_about_webpacker
      webpacker = Webpacker.new(destination_root)
      return unless webpacker.detected?

      uses = webpacker.helper_uses
      say "Found Webpacker/Shakapacker (#{webpacker.found}). rspack_rails does not read it: " \
          "its entries in app/javascript/packs are not built.", :yellow
      say "#{uses.size} pack helper call(s) need replacing, for example:", :yellow if uses.any?
      uses.first(5).each { |use| say "  #{use}", :yellow }
      say "See docs/migrating.md#from-webpacker-or-shakapacker. `bin/rails rspack:doctor` lists them all.", :yellow
    end

    # Removes a gem from the Gemfile, along with the comment line describing it.
    def remove_gem(name)
      gem_line = /^[ \t]*gem[ \t]+["']#{Regexp.escape(name)}["'].*\n/
      gsub_file "Gemfile", /^[ \t]*#.*\n(?=#{gem_line.source})/, ""
      gsub_file "Gemfile", gem_line, ""
    end

    # Reads package.json, yields it and writes it back.
    def update_package_json
      package = JSON.parse(rspack_app.read("package.json"))
      yield package
      rspack_app.path("package.json").write("#{JSON.pretty_generate(package)}\n")
    end

    # Rails' `bin/ci` runs config/ci.rb: check the rspack setup there, after bin/setup
    # has installed the node modules. Does nothing in a file without that step.
    def add_doctor_to_ci
      ci = rspack_app.read("config/ci.rb")
      setup = /^([ \t]*)step ["']Setup["'].*\n/
      return if ci.nil? || ci.include?("rspack:doctor") || !ci.match?(setup)

      say "Adding rspack:doctor to config/ci.rb"
      rspack_app.path("config/ci.rb").write(ci.sub(setup) do |line|
        "#{line}#{Regexp.last_match(1)}step \"Setup: Rspack\", \"bin/rails rspack:doctor\"\n"
      end)
    end

    # Dockerfile (Kamal), .devcontainer and bin/setup, when the app has them.
    def configure_containers(package_manager, port:)
      edit_container_file("Dockerfile", "install Node.js and node modules in the build stage") do |content|
        Containers.add_node_to_dockerfile(content, package_manager, node_version: Containers.local_node_version)
      end
      edit_container_file(".devcontainer/devcontainer.json",
                          "add the #{Containers::NODE_FEATURE} feature and forward port #{port}") do |content|
        Containers.add_node_to_devcontainer(content, port)
      end
      edit_container_file("bin/setup", "run `#{package_manager.install_command}`") do |content|
        Containers.add_js_install_to_setup(content, package_manager)
      end
    end

    def edit_container_file(path, change)
      content = rspack_app.read(path)
      return unless content

      updated = yield content
      return say("Could not update #{path} automatically; #{change} by hand.", :yellow) unless updated
      return if updated == content

      say "Updating #{path}: #{change}"
      rspack_app.path(path).write(updated)
    end
  end
end
