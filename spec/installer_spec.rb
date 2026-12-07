# frozen_string_literal: true

require "json"
require "stringio"
require "thor"
require "tmpdir"
require "rspack_rails/installer"

RSpec.describe RspackRails::Installer do
  # Stands in for the Rails generator that runs an application template.
  let(:host_class) do
    Class.new(Thor) do
      include Thor::Actions
      include RspackRails::Installer
    end
  end

  around do |example|
    Dir.mktmpdir do |dir|
      @root = Pathname(dir)
      Dir.chdir(dir) { example.run }
    end
  end

  let(:quiet_shell) do
    Class.new(Thor::Shell::Basic) do
      def stdout = (@stdout ||= StringIO.new)
      def stderr = stdout
    end
  end

  let(:host) { host_class.new([], {}, destination_root: @root.to_s, shell: quiet_shell.new) }

  def write(path, content = "")
    file = @root.join(path)
    file.dirname.mkpath
    file.write(content)
  end

  it "removes a gem and the comment above it" do
    write("Gemfile", %(gem "rails"\n# Use Tailwind CSS\ngem "tailwindcss-rails"\ngem "puma"\n))
    host.remove_gem("tailwindcss-rails")
    expect(@root.join("Gemfile").read).to eq(%(gem "rails"\ngem "puma"\n))
  end

  it "rewrites package.json" do
    write("package.json", JSON.generate(name: "app"))
    host.update_package_json { |package| package["scripts"] = { "build" => "rspack build" } }
    expect(JSON.parse(@root.join("package.json").read)).to eq("name" => "app",
                                                              "scripts" => { "build" => "rspack build" })
  end

  describe "#add_doctor_to_ci" do
    let(:ci) { %(CI.run do\n  step "Setup", "bin/setup --skip-server"\n  step "Style: Ruby", "bin/rubocop"\nend\n) }

    it "adds the doctor right after bin/setup, once" do
      write("config/ci.rb", ci)
      2.times { host.add_doctor_to_ci }
      expect(@root.join("config/ci.rb").read).to eq(
        ci.sub(%(--skip-server"\n), %(--skip-server"\n  step "Setup: Rspack", "bin/rails rspack:doctor"\n))
      )
    end

    it "leaves a file without a Setup step as it is, and creates none" do
      host.add_doctor_to_ci
      expect(@root.join("config/ci.rb")).not_to exist

      write("config/ci.rb", "CI.run do\nend\n")
      host.add_doctor_to_ci
      expect(@root.join("config/ci.rb").read).to eq("CI.run do\nend\n")
    end
  end

  describe "#ensure_not_importmap!" do
    def output
      host.shell.stdout.string
    end

    it "stops on an importmap-rails app, naming rspack:migrate, and changes nothing" do
      write("config/importmap.rb", %(pin "application"\n))
      expect { host.ensure_not_importmap! }.to raise_error(SystemExit)
      expect(output).to include("importmap-rails", "rspack:migrate", "Nothing was changed")
    end

    it "stops on a jsbundling-rails app" do
      write("package.json", JSON.generate(scripts: { build: "esbuild app/javascript/*.* --bundle" }))
      expect { host.ensure_not_importmap! }.to raise_error(SystemExit)
      expect(output).to include("jsbundling-rails", "rspack:migrate")
    end

    it "lets an app without either through, and lets rspack:migrate through" do
      expect { host.ensure_not_importmap! }.not_to raise_error
      write("config/importmap.rb", %(pin "application"\n))
      host.instance_variable_set(:@rspack_migrating, true)
      expect { host.ensure_not_importmap! }.not_to raise_error
    end
  end

  describe "#apply_presets" do
    before { write("package.json", JSON.generate(name: "app", scripts: { "typecheck" => "mine" })) }

    it "does nothing without presets" do
      host.apply_presets([])
      expect(@root.join("app/javascript")).not_to exist
    end

    it "writes the entry and tsconfig.json, and keeps a typecheck script the app has" do
      host.apply_presets(%w[typescript])
      expect(@root.join("app/javascript/application.ts")).to exist
      expect(@root.join("tsconfig.json")).to exist
      expect(JSON.parse(@root.join("package.json").read)["scripts"]).to eq("typecheck" => "mine")
    end

    it "keeps an existing entry point instead of adding one that shadows it" do
      write("app/javascript/application.js", "console.log(1)")
      host.apply_presets(%w[typescript])
      expect(@root.join("app/javascript/application.ts")).not_to exist
    end

    it "writes the Hotwire entry and controllers, keeping controllers the app has" do
      write("app/javascript/controllers/hello_controller.js", "mine")
      host.apply_presets(%w[hotwire])
      expect(@root.join("app/javascript/application.js").read).to include("turbo-rails")
      expect(@root.join("app/javascript/controllers/index.js")).to exist
      expect(@root.join("app/javascript/controllers/hello_controller.js").read).to eq("mine")
    end

    it "adds the Tailwind CSS loader to the config and tells to import the stylesheet into an existing entry" do
      write("rspack.config.mjs", File.read(File.expand_path("../lib/install/rspack.config.mjs", __dir__)))
      write("app/javascript/application.js", "mine")
      host.apply_presets(%w[tailwind])
      expect(@root.join("rspack.config.mjs").read).to include("@tailwindcss/webpack")
      expect(@root.join("app/javascript/application.js").read).to eq("mine")
      expect(@root.join("app/javascript/application.css").read).to include("@import")
    end

    it "keeps an existing tsconfig.json" do
      write("tsconfig.json", "{}")
      host.apply_presets(%w[typescript])
      expect(@root.join("tsconfig.json").read).to eq("{}")
    end
  end

  describe "#preset_commands" do
    let(:pm) { RspackRails::PackageManager.new(@root) }

    it "builds the add commands for the presets" do
      expect(host.preset_commands(%w[typescript], pm)).to eq(["npm install --save-dev typescript"])
      expect(host.preset_commands(%w[hotwire typescript], pm, gemfile: ""))
        .to eq(["npm install @hotwired/turbo-rails @hotwired/stimulus", "npm install --save-dev typescript",
                "bundle add turbo-rails"])
      expect(host.preset_commands([], pm)).to eq([])
    end

    it "reads the Gemfile of the app" do
      write("Gemfile", %(gem "turbo-rails"\n))
      expect(host.preset_commands(%w[hotwire], pm)).to eq(["npm install @hotwired/turbo-rails @hotwired/stimulus"])
    end
  end

  describe "#add_stylesheet_tag" do
    it "adds the tag before </head> once" do
      write("app/views/layouts/application.html.erb", "<head>\n  </head>\n")
      2.times { host.add_stylesheet_tag }
      expect(@root.join("app/views/layouts/application.html.erb").read.scan("rspack_stylesheet_tag").size).to eq(1)
    end

    it "uses Slim syntax in a Slim layout" do
      write("app/views/layouts/application.html.slim", "html\n  head\n    title App\n  body\n    == yield\n")
      host.add_stylesheet_tag
      expect(@root.join("app/views/layouts/application.html.slim").read).to eq(
        "html\n  head\n    title App\n    " \
        "= rspack_stylesheet_tag \"application\", \"data-turbo-track\": \"reload\"\n  body\n    == yield\n"
      )
    end
  end

  describe "#replace_in_layouts" do
    let(:tag) { %(rspack_javascript_tag "application") }

    it "puts the tag where each layout and layout partial had the helper" do
      write("app/views/layouts/application.html.erb", "<head>\n    <%= javascript_importmap_tags %>\n</head>\n")
      write("app/views/layouts/admin.html.haml", "%head\n  = javascript_importmap_tags\n  = csrf_meta_tags\n")
      write("app/views/layouts/_head.html.erb", "<%= javascript_importmap_tags %>\n")
      host.replace_in_layouts("javascript_importmap_tags", tag)
      expect(@root.join("app/views/layouts/application.html.erb").read).to eq("<head>\n    <%= #{tag} %>\n</head>\n")
      expect(@root.join("app/views/layouts/admin.html.haml").read).to eq("%head\n  = #{tag}\n  = csrf_meta_tags\n")
      expect(@root.join("app/views/layouts/_head.html.erb").read).to eq("<%= #{tag} %>\n")
    end

    it "removes a call with arguments, which may load another entry" do
      write("app/views/layouts/admin.html.erb", %(<head>\n  <%= javascript_importmap_tags "admin" %>\n</head>\n))
      host.replace_in_layouts("javascript_importmap_tags", tag)
      expect(@root.join("app/views/layouts/admin.html.erb").read).to eq("<head>\n</head>\n")
    end
  end

  describe "#add_stylesheet_tag" do
    let(:script) { %(<%= rspack_javascript_tag "application", "data-turbo-track": "reload" %>) }
    let(:stylesheet) { %(<%= rspack_stylesheet_tag "application", "data-turbo-track": "reload" %>) }

    it "links the CSS next to every layout's application script" do
      write("app/views/layouts/application.html.erb", "<head>\n    #{script}\n</head>\n")
      write("app/views/layouts/admin.html.erb", "<head>\n  #{script}\n</head>\n")
      write("app/views/layouts/mailer.html.erb", "<head>\n</head>\n")
      host.add_stylesheet_tag
      expect(@root.join("app/views/layouts/application.html.erb").read)
        .to eq("<head>\n    #{script}\n    #{stylesheet}\n</head>\n")
      expect(@root.join("app/views/layouts/admin.html.erb").read)
        .to eq("<head>\n  #{script}\n  #{stylesheet}\n</head>\n")
      expect(@root.join("app/views/layouts/mailer.html.erb").read).to eq("<head>\n</head>\n")
    end

    it "adds nothing to the layout when the <head> partial it renders has both tags" do
      write("app/views/layouts/application.html.erb", %(<head>\n  <%= render "layouts/head" %>\n</head>\n))
      write("app/views/layouts/_head.html.erb", "#{script}\n")
      host.add_stylesheet_tag
      expect(@root.join("app/views/layouts/_head.html.erb").read).to eq("#{script}\n#{stylesheet}\n")
      expect(@root.join("app/views/layouts/application.html.erb").read).not_to include("rspack_stylesheet_tag")
    end
  end

  it "does not add a tag to the layout when a layout partial it renders has it" do
    write("app/views/layouts/application.html.erb", %(<head>\n  <%= render "layouts/head" %>\n</head>\n))
    write("app/views/layouts/_head.html.erb", %(<%= rspack_javascript_tag "application" %>\n))
    host.add_to_layout(%(rspack_javascript_tag "application"), marker: "rspack_javascript_tag")
    expect(@root.join("app/views/layouts/application.html.erb").read).not_to include("rspack_javascript_tag")
  end

  describe ".run" do
    it "raises with the task name when the template fails" do
      allow(described_class).to receive(:system).and_return(false)
      expect { described_class.run("migrate") }.to raise_error(RspackRails::Error, "rspack:install:migrate failed")
    end
  end

  it "warns about Webpacker and the helpers still in the views, and changes nothing" do
    write("config/webpacker.yml")
    write("app/views/home/index.html.erb", %(<%= javascript_pack_tag "home" %>))

    host.warn_about_webpacker

    output = host.shell.stdout.string
    expect(output).to include("Found Webpacker/Shakapacker (config/webpacker.yml)")
    expect(output).to include("app/views/home/index.html.erb:1 javascript_pack_tag -> rspack_javascript_tag")
    expect(@root.join("app/views/home/index.html.erb").read).to eq(%(<%= javascript_pack_tag "home" %>))
  end

  it "says nothing about Webpacker in an app without it" do
    host.warn_about_webpacker
    expect(host.shell.stdout.string).to eq("")
  end
end
