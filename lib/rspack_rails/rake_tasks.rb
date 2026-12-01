# frozen_string_literal: true

require "fileutils"
require "pathname"
require_relative "build_fingerprint"

module RspackRails
  # Helpers for the tasks in lib/tasks/rspack_rails.rake.
  module RakeTasks
    RSDOCTOR_PACKAGE = "@rsdoctor/rspack-plugin"
    REPORT = "tmp/rsdoctor/rsdoctor-report.html"

    module_function

    # Runs a shell command in the app, or raises with the command that failed.
    def run!(command, env: {}, root: Rails.root)
      system(env, command, chdir: root) || raise(Error, "#{command} failed")
    end

    # Installs every package, devDependencies included. Rspack and the loaders in
    # rspack.config.mjs are build tools, usually saved with --dev, and npm, yarn and
    # pnpm skip devDependencies when the shell has NODE_ENV=production (Docker, Kamal).
    # The build step sets its own NODE_ENV.
    def install_dependencies!(package_manager, root: Rails.root)
      run!(package_manager.install_command, env: { "NODE_ENV" => "development" }, root: root)
    end

    # Builds for production with Rsdoctor on, which writes a report of bundle and module
    # sizes, duplicate packages and build timings. Returns the path of the report.
    def analyze!(package_manager, root: Rails.root)
      root = Pathname(root)
      ensure_rsdoctor!(package_manager, root)
      run!(package_manager.run_command("build"), env: { "RSDOCTOR" => "true", "NODE_ENV" => "production" }, root: root)
      # The output is a production build now: let the next rspack:build make its own.
      FileUtils.rm_f(root.join(BuildFingerprint::PATH))
      root.join(REPORT).tap { |report| raise Error, "Rsdoctor wrote no report to #{REPORT}" unless report.file? }
    end

    # The config must load the plugin, and the package must be installed (it is added when not).
    def ensure_rsdoctor!(package_manager, root)
      unless root.join("rspack.config.mjs").read.include?("RsdoctorRspackPlugin")
        raise Error, "rspack.config.mjs does not load Rsdoctor. Add it as docs/production.md#bundle-analysis shows."
      end
      return if root.join("node_modules", RSDOCTOR_PACKAGE).directory?

      run!(package_manager.add_dev_command(RSDOCTOR_PACKAGE), env: { "NODE_ENV" => "development" }, root: root)
    end
  end
end
