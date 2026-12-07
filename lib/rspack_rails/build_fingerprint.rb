# frozen_string_literal: true

require "digest"
require "pathname"
require_relative "app"
require_relative "manifest"
require_relative "package_manager"
require_relative "version"

module RspackRails
  # A digest of everything a build reads, stored next to the build's output.
  # `rspack:build` compares it with the stored one and skips the build when
  # nothing changed, so `bin/rails test` and a repeated `assets:precompile`
  # do not run rspack again.
  #
  # Environment variables the Rspack config reads (for a DefinePlugin, say) are
  # not tracked, except RAILS_ENV and NODE_ENV: run with RSPACK_FORCE_BUILD=1
  # after changing one.
  class BuildFingerprint
    PATH = "#{Manifest::OUTPUT_DIR}/.rspack-build-fingerprint".freeze
    # Directories read as source. Views, helpers and components are in the list
    # because Tailwind CSS scans them for class names.
    DIRECTORIES = %w[app/javascript app/views app/helpers app/components app/assets].freeze
    # Tailwind CSS scans the whole app, so any of its code can add a class to the CSS.
    TAILWIND_DIRECTORIES = %w[app lib config].freeze
    CONFIG_FILES = %w[
      rspack.config.mjs package.json tsconfig.json .browserslistrc
      postcss.config.js postcss.config.cjs postcss.config.mjs postcss.config.ts
      tailwind.config.js tailwind.config.cjs tailwind.config.mjs tailwind.config.ts
    ].freeze
    FILES = (CONFIG_FILES + PackageManager::MANAGERS.values.flat_map(&:lockfiles)).freeze
    ENV_KEYS = %w[RAILS_ENV NODE_ENV].freeze

    def initialize(root, env: ENV)
      @root = Pathname(root)
      @env = env
    end

    # The digest of the app's inputs now.
    def current
      digest = Digest::SHA256.new
      digest << "rspack_rails #{VERSION}\n"
      ENV_KEYS.each { |key| digest << "#{key}=#{@env[key]}\n" }
      inputs.each do |file|
        digest << file.relative_path_from(@root).to_s << "\0" << Digest::SHA256.file(file).digest
      end
      digest.hexdigest
    end

    # Whether the last build used these inputs and its output is still there.
    def fresh?(digest = current)
      @root.join(Manifest::PATH).file? && stored == digest
    end

    def store!(digest)
      path = @root.join(PATH)
      path.dirname.mkpath
      path.write(digest)
    end

    private

    def stored
      path = @root.join(PATH)
      path.read.strip if path.file?
    end

    def directories
      package = App.new(@root).package_json
      tailwind = %w[dependencies devDependencies].any? { |key| package[key]&.key?("tailwindcss") }
      tailwind ? DIRECTORIES + TAILWIND_DIRECTORIES : DIRECTORIES
    end

    def inputs
      files = directories.flat_map { |dir| Dir.glob(@root.join(dir, "**", "*"), File::FNM_DOTMATCH) }
      files += FILES.map { |file| @root.join(file).to_s }
      files.select { |file| File.file?(file) }.map { |file| Pathname(file) }.uniq.sort
    end
  end
end
