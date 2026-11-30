# frozen_string_literal: true

require_relative "checks"
require_relative "../webpacker"

module RspackRails
  class Doctor
    # Webpacker or Shakapacker left in the app. Their pack helpers do not exist
    # without the gem, so a view that still calls one raises when it renders.
    class WebpackerChecks < Checks
      SHOWN = 5

      def checks
        [webpacker_check]
      end

      private

      def webpacker_check
        webpacker = Webpacker.new(root)
        return unless webpacker.detected?

        uses = webpacker.helper_uses
        detail = "#{webpacker.found} still in the app"
        detail += "; #{uses.size} pack helper call(s) in #{uses.map(&:path).uniq.size} file(s)" if uses.any?
        Check.new(:warn, "Webpacker", detail, hint(uses))
      end

      def hint(uses)
        lines = uses.first(SHOWN).map(&:to_s)
        lines << "...and #{uses.size - SHOWN} more" if uses.size > SHOWN
        lines << "Replace the pack helpers, then remove config/webpacker.yml and the old packages " \
                 "(docs/migrating.md#from-webpacker-or-shakapacker)"
        lines
      end
    end
  end
end
