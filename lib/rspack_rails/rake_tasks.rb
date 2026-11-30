# frozen_string_literal: true

module RspackRails
  # Helpers for the tasks in lib/tasks/rspack_rails.rake.
  module RakeTasks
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
  end
end
