# frozen_string_literal: true

require_relative "checks"
require_relative "../containers"

module RspackRails
  class Doctor
    # Where rspack runs outside `rspack build`: bin/dev, Docker deploys and
    # dev containers.
    class ProcessChecks < Checks
      BIN_DEV_TEMPLATE = File.expand_path("../../install/dev", __dir__)
      DEFAULT_PROCFILE = "web: env RUBY_DEBUG_OPEN=true bin/rails server\n"

      def checks
        [bin_dev_check, procfile_check, dockerfile_check, lockfile_check, devcontainer_check]
      end

      private

      # bin/dev starts Rails and the dev server together, from Procfile.dev.
      def bin_dev_check
        script = read("bin/dev")
        write_script = -> { write_bin_dev }
        return Check.new(:warn, "bin/dev", "missing", "Run `bin/rails rspack:install`", write_script) unless script

        unless script.include?("Procfile.dev")
          return Check.new(:warn, "bin/dev", "does not start Procfile.dev, so the dev server is not started",
                           "Run `bin/rails rspack:install`", write_script)
        end
        return Check.new(:ok, "bin/dev", "starts Procfile.dev") if executable?("bin/dev")

        Check.new(:warn, "bin/dev", "is not executable", "Run `chmod +x bin/dev`",
                  -> { app.path("bin/dev").chmod(0o755) })
      end

      def write_bin_dev
        path = app.path("bin/dev")
        path.dirname.mkpath
        path.write(File.read(BIN_DEV_TEMPLATE))
        path.chmod(0o755)
      end

      # Sets the js process of Procfile.dev, creating the file when there is none.
      def write_js_process
        js_process = "js: #{package_manager.run_command("dev")}\n"
        content = read("Procfile.dev")
        updated = if content.nil?
                    "#{DEFAULT_PROCFILE}#{js_process}"
                  elsif content.match?(/^js:/)
                    content.sub(/^js:.*\n?/, js_process)
                  else
                    "#{content.chomp}\n#{js_process}"
                  end
        app.path("Procfile.dev").write(updated)
      end

      # A Docker build installs node modules from the lockfile, frozen.
      def lockfile_check
        return unless read("Dockerfile")

        lockfile = package_manager.lockfile
        return Check.new(:ok, "Lockfile", lockfile) if exist?(lockfile)

        Check.new(:warn, "Lockfile", "#{lockfile} is missing, which `#{package_manager.frozen_install_command}` " \
                                     "in the Docker build needs",
                  "Run `#{package_manager.install_command}` and commit #{lockfile}",
                  -> { run(package_manager.install_command) })
      end

      def procfile_check
        procfile = read("Procfile.dev")
        if procfile&.match?(/^js: .*\bdev$/)
          Check.new(:ok, "Procfile.dev", "runs the dev server")
        elsif procfile&.match?(/^js:/)
          Check.new(:warn, "Procfile.dev", "js process does not run `dev`",
                    "Use `js: #{package_manager.run_command("dev")}` for HMR", -> { write_js_process })
        else
          Check.new(:warn, "Procfile.dev", "no js process", "Run `bin/rails rspack:install`", -> { write_js_process })
        end
      end

      # Kamal and other Docker deploys run assets:precompile, which runs rspack.
      def dockerfile_check
        dockerfile = read("Dockerfile")
        return unless dockerfile
        return Check.new(:ok, "Dockerfile", "installs Node.js and node modules") if
          Containers.dockerfile_ready?(dockerfile)

        Check.new(:error, "Dockerfile", "does not install Node.js and node modules; assets:precompile will fail",
                  "Re-run `bin/rails rspack:install`, or install Node.js and run " \
                  "`#{package_manager.frozen_install_command}` in the build stage")
      end

      def devcontainer_check
        devcontainer = read(".devcontainer/devcontainer.json")
        return unless devcontainer

        port = config.dev_server_port
        return Check.new(:ok, "Dev container", "has Node.js and forwards #{port}") if
          Containers.devcontainer_ready?(devcontainer, port)

        Check.new(:warn, "Dev container", "needs Node.js and port #{port} forwarded for the dev server",
                  "Re-run `bin/rails rspack:install`")
      end
    end
  end
end
