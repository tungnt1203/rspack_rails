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

  describe "#apply_presets" do
    before do
      write("package.json", JSON.generate(name: "app", scripts: { "typecheck" => "mine" }))
      write("rspack.config.mjs", File.read(File.expand_path("../lib/install/rspack.config.mjs", __dir__)))
      write("app/helpers/application_helper.rb", "module ApplicationHelper\nend\n")
    end

    it "does nothing without presets" do
      host.apply_presets([])
      expect(@root.join("app/javascript")).not_to exist
    end

    it "writes the React entry, edits the config and adds the helper once" do
      2.times { host.apply_presets(%w[react]) }
      expect(@root.join("app/javascript/application.jsx").read).to include("createRoot")
      expect(@root.join("app/javascript/components/Hello.jsx")).to exist
      expect(@root.join("rspack.config.mjs").read.scan("new ReactRefreshRspackPlugin()").size).to eq(1)
      expect(@root.join("app/helpers/application_helper.rb").read.scan("def react_component").size).to eq(1)
      expect(@root.join("app/helpers/application_helper.rb").read).to start_with("module ApplicationHelper\n  # ")
    end

    it "adds typecheck without replacing one the app has" do
      host.apply_presets(%w[typescript])
      expect(JSON.parse(@root.join("package.json").read)["scripts"]).to eq("typecheck" => "mine")
      expect(@root.join("tsconfig.json")).to exist
    end

    it "keeps an existing entry point instead of adding one that shadows it" do
      write("app/javascript/application.js", "console.log(1)")
      host.apply_presets(%w[react])
      expect(@root.join("app/javascript/application.jsx")).not_to exist
      expect(@root.join("app/javascript/components/Hello.jsx")).to exist
    end

    it "keeps an existing tsconfig.json" do
      write("tsconfig.json", "{}")
      host.apply_presets(%w[typescript])
      expect(@root.join("tsconfig.json").read).to eq("{}")
    end
  end

  describe "#preset_commands" do
    it "builds one add command for dependencies and one for dev dependencies" do
      pm = RspackRails::PackageManager.new(@root)
      expect(host.preset_commands(%w[react typescript], pm)).to eq(
        ["npm install react react-dom",
         "npm install --save-dev @rspack/plugin-react-refresh react-refresh typescript @types/react @types/react-dom"]
      )
      expect(host.preset_commands([], pm)).to eq([])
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
