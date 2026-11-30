# frozen_string_literal: true

require_relative "checks"
require_relative "../layouts"
require_relative "../webpacker"

module RspackRails
  class Doctor
    # Whether the layouts link rspack's scripts and stylesheets, and nothing
    # that would load them twice.
    class LayoutChecks < Checks
      def checks
        [layout_check, stylesheet_check, webpacker_check]
      end

      private

      def layout_check
        return Check.new(:warn, "Layout", "no layout found in #{Layouts::DIR}") if layouts.empty?

        importmap = layouts_including("javascript_importmap_tags")
        if importmap.any?
          return Check.new(:warn, "Layout", "#{names(importmap)} still includes javascript_importmap_tags",
                           "Remove it if rspack replaces importmap, or the app may load JavaScript twice")
        end
        rspack = layouts_including("rspack_javascript_tag")
        return Check.new(:ok, "Layout", "#{names(rspack)} #{verb(rspack, "uses")} rspack_javascript_tag") if rspack.any?

        missing_layout_tag_check
      end

      def missing_layout_tag_check
        tag = Layouts.tag(layouts.first, 'rspack_javascript_tag "application"')
        Check.new(:warn, "Layout", "no layout uses rspack_javascript_tag",
                  "Add #{tag} to #{layouts.first} to get the dev server and HMR")
      end

      # Pack helpers do not exist without Webpacker or Shakapacker, so they raise at render time.
      def webpacker_check
        webpacker = Webpacker.new(root)
        return unless webpacker.detected?

        uses = webpacker.helper_uses
        found = (webpacker.configs + webpacker.packages).join(", ")
        detail = "#{found} still in the app"
        detail += "; #{uses.size} pack helper call(s) in #{uses.map(&:path).uniq.size} file(s)" if uses.any?
        Check.new(:warn, "Webpacker", detail, webpacker_hint(uses))
      end

      def webpacker_hint(uses)
        lines = uses.first(5).map do |use|
          "#{use.path}:#{use.line} #{use.helper} -> #{Webpacker::HELPERS.fetch(use.helper)}"
        end
        lines << "...and #{uses.size - 5} more" if uses.size > 5
        lines << "Replace the pack helpers, then remove config/webpacker.yml and the old packages " \
                 "(docs/migrating.md#from-webpacker-or-shakapacker)"
        lines.join("\n    → ")
      end

      def stylesheet_check
        return if built_entries.dig("application", "css").to_a.empty?

        linked = layouts_including("rspack_stylesheet_tag")
        if linked.any?
          return Check.new(:ok, "Stylesheet", "#{names(linked)} #{verb(linked, "uses")} rspack_stylesheet_tag")
        end

        Check.new(:warn, "Stylesheet", "the application entry builds CSS that no layout links",
                  %(Add <%= rspack_stylesheet_tag "application" %> to your layout))
      end
    end
  end
end
