# frozen_string_literal: true

require_relative "app"

module RspackRails
  # Finds what is left of Webpacker or Shakapacker in an app. Pure inspection:
  # nothing here writes files. Used by `rspack:install` and `rspack:doctor` to
  # warn about helpers that no longer exist once rspack_rails is in place.
  class Webpacker
    CONFIGS = %w[config/webpacker.yml config/shakapacker.yml].freeze
    PACKAGES = %w[@rails/webpacker shakapacker @rails/webpacker-compat].freeze

    # Each pack helper and the rspack_rails helper that replaces it.
    HELPERS = {
      "javascript_pack_tag" => "rspack_javascript_tag",
      "stylesheet_pack_tag" => "rspack_stylesheet_tag",
      "javascript_packs_with_chunks_tag" => "rspack_javascript_tag",
      "asset_pack_path" => "rspack_asset_path",
      "asset_pack_url" => "rspack_asset_path",
      "image_pack_tag" => "rspack_image_tag",
      "favicon_pack_tag" => "rspack_favicon_tag"
    }.freeze
    HELPER_PATTERN = /\b(#{HELPERS.keys.join("|")})\b/

    # One call to a pack helper: "app/views/layouts/application.html.erb:4 javascript_pack_tag -> rspack_javascript_tag"
    Use = Struct.new(:path, :line, :helper, keyword_init: true) do
      def replacement
        HELPERS.fetch(helper)
      end

      def to_s
        "#{path}:#{line} #{helper} -> #{replacement}"
      end
    end

    VIEW_GLOBS = %w[app/views/**/* app/helpers/**/*.rb app/components/**/*].freeze

    def initialize(root)
      @app = App.new(root)
    end

    def detected?
      configs.any? || packages.any?
    end

    # config/webpacker.yml and config/shakapacker.yml, when they exist.
    def configs
      CONFIGS.select { |path| @app.file?(path) }
    end

    # Webpacker/Shakapacker packages in package.json.
    def packages
      json = @app.package_json
      names = json.fetch("dependencies", {}).keys + json.fetch("devDependencies", {}).keys
      names & PACKAGES
    end

    # Every call to a pack helper in the views, helpers and components.
    def helper_uses
      @helper_uses ||= VIEW_GLOBS.flat_map { |glob| Dir.glob(glob, base: @app.root.to_s) }.sort.uniq.flat_map do |path|
        uses_in(path)
      end
    end

    # "config/webpacker.yml, shakapacker": what was found, for messages.
    def found
      (configs + packages).join(", ")
    end

    private

    def uses_in(path)
      return [] unless @app.file?(path)

      @app.read(path).each_line.with_index(1).flat_map do |text, number|
        text.scan(HELPER_PATTERN).map { |(helper)| Use.new(path: path, line: number, helper: helper) }
      end
    rescue ArgumentError, EncodingError
      []
    end
  end
end
