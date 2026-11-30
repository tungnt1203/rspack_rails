# frozen_string_literal: true

# Rails application template run by `bin/rails rspack:install`.
require "rspack_rails/installer"
require "rspack_rails/webpacker"
extend RspackRails::Installer

pm = RspackRails::PackageManager.detect(Rails.root)
ensure_package_manager! pm

webpacker = RspackRails::Webpacker.new(Rails.root)
if webpacker.detected?
  uses = webpacker.helper_uses
  say "Found Webpacker/Shakapacker (#{(webpacker.configs + webpacker.packages).join(", ")}). " \
      "rspack_rails does not read it: its entries in app/javascript/packs are not built.", :yellow
  say "#{uses.size} pack helper call(s) need replacing, for example:", :yellow if uses.any?
  uses.first(5).each do |use|
    say "  #{use.path}:#{use.line} #{use.helper} -> #{RspackRails::Webpacker::HELPERS.fetch(use.helper)}", :yellow
  end
  say "See docs/migrating.md#from-webpacker-or-shakapacker. `bin/rails rspack:doctor` lists them all.", :yellow
end

# Rspack writes to public/rspack, which Rails serves under /rspack/.
# Nothing in it is committed or shipped in a Docker build context.
{ ".gitignore" => "\n/public/rspack\n/node_modules\n", ".dockerignore" => "\n/public/rspack\n" }.each do |ignore, lines|
  next unless File.exist?(ignore) && !File.read(ignore).match?(%r{^/?public/rspack\b})

  say "Leaving public/rspack out of #{ignore}"
  append_to_file ignore, lines
end

say "Creating rspack entry point"
# An existing application.ts (or .jsx, .tsx) is the entry; a new .js would shadow it.
unless RspackRails::Entrypoints.main_entry(Rails.root)
  copy_file "#{__dir__}/application.js", "app/javascript/application.js"
end
copy_file "#{__dir__}/rspack.config.mjs", "rspack.config.mjs"

say "Configuring package.json"
copy_file "#{__dir__}/package.json", "package.json" unless File.exist?("package.json")
update_package_json do |package|
  scripts = package["scripts"] ||= {}
  scripts["build"] = "rspack build"
  scripts["build:watch"] = "rspack build --watch"
  scripts["dev"] = "rspack serve"
  # import "#/lib/utils" for app/javascript/lib/utils (Node.js subpath imports, which rspack resolves).
  (package["imports"] ||= {})["#/*"] ||= "./app/javascript/*"
end

js_tag = %(rspack_javascript_tag "application", "data-turbo-track": "reload")
if (layout = self.layout)
  content = File.read(layout)
  if content.include?("javascript_importmap_tags")
    say "Found javascript_importmap_tags in #{layout}. Remove it if you are replacing importmap with rspack.",
        :yellow
  end
  # <%= javascript_include_tag "application" ... %> in ERB, = javascript_include_tag ... in Slim/Haml.
  include_tag = if RspackRails::Layouts.erb?(layout)
                  /<%= javascript_include_tag "application".*%>/
                else
                  /=[ \t]*javascript_include_tag[ (]"application".*$/
                end
  if content.match?(include_tag)
    say "Switching javascript_include_tag to rspack_javascript_tag"
    gsub_file layout, include_tag, RspackRails::Layouts.tag(layout, js_tag)
  else
    add_to_layout js_tag, marker: "rspack_javascript_tag"
  end
else
  say "Add this to your layout: <%= #{js_tag} %>", :yellow
end
add_stylesheet_tag # empty until a stylesheet is imported from JavaScript

say "Configuring bin/dev"
js_process = "js: #{pm.run_command("dev")}"
if !File.exist?("Procfile.dev")
  create_file "Procfile.dev", "web: env RUBY_DEBUG_OPEN=true bin/rails server\n#{js_process}\n"
elsif File.read("Procfile.dev").match?(/^js: .*build:watch$/)
  gsub_file "Procfile.dev", /^js: .*build:watch$/, js_process
elsif !File.read("Procfile.dev").match?(/^js:/)
  append_to_file "Procfile.dev", "#{js_process}\n"
end

unless File.exist?("bin/dev") && File.read("bin/dev").include?("Procfile.dev")
  copy_file "#{__dir__}/dev", "bin/dev", force: true
  chmod "bin/dev", 0o755, verbose: false
end

configure_containers pm, port: RspackRails.config.dev_server_port

say "Installing @rspack/cli, @rspack/core and @rspack/dev-server (Rspack #{RspackRails::RspackVersion::MAJOR})"
rspack_packages = %w[@rspack/cli @rspack/core @rspack/dev-server].map { |name| RspackRails::RspackVersion.pin(name) }
run pm.add_dev_command(*rspack_packages), abort_on_failure: true

# rspack:migrate and template.rb (RSPACK_TEMPLATE) have more steps after this one.
unless @rspack_migrating || ENV["RSPACK_TEMPLATE"]
  say "rspack_rails installed. Run bin/dev to start developing.", :green
end
