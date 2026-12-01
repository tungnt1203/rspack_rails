# frozen_string_literal: true

require "json"
require "stringio"
require "tmpdir"
require "rspack_rails/doctor"

RSpec.describe RspackRails::Doctor do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = Pathname(dir)
      example.run
    end
  end

  let(:config) { RspackRails::Configuration.new({}).tap { |c| c.dev_server_enabled = true } }
  let(:dev_server) { instance_double(RspackRails::DevServer, running?: true) }

  def write(path, content = "")
    file = @root.join(path)
    file.dirname.mkpath
    file.write(content)
  end

  def install_package(name, version: "2.3.2", engines: nil)
    data = { name: name, version: version, engines: engines }.compact
    write("node_modules/#{name}/package.json", JSON.generate(data))
  end

  # public/rspack/.rspack-manifest.json, as a build writes it.
  def write_build(**entries)
    listed = entries.transform_values do |files|
      { js: files[:js] || [], css: files[:css] || [], stylesheetOnly: false }
    end
    write(RspackRails::Manifest::PATH, JSON.generate(entries: listed))
  end

  def doctor(node_version: "v22.12.0")
    described_class.new(@root, config: config, dev_server: dev_server, node_version: node_version)
  end

  def check(name, **options)
    doctor(**options).checks.find { |c| c.name == name }
  end

  def set_up_complete_app
    install_package("@rspack/core", engines: { node: "^20.19.0 || >=22.12.0" })
    install_package("@rspack/cli")
    install_package("@rspack/dev-server")
    write("rspack.config.mjs", File.read(File.expand_path("../lib/install/rspack.config.mjs", __dir__)))
    write("package.json", JSON.generate(scripts: { build: "rspack build", dev: "rspack serve" }))
    write("app/javascript/application.js")
    write_build(application: { js: %w[application-1a2b3c4d.js] })
    set_up_app_files
  end

  def set_up_app_files
    write("app/views/layouts/application.html.erb", '<%= rspack_javascript_tag "application" %>')
    write("Procfile.dev", "web: bin/rails server\njs: npm run dev\n")
    write("bin/dev", "#!/usr/bin/env ruby\nexec \"foreman\", \"start\", \"-f\", \"Procfile.dev\"\n")
    @root.join("bin/dev").chmod(0o755)
  end

  it "passes a fully set up app" do
    set_up_complete_app
    expect(doctor.checks.map(&:status).uniq).to eq([:ok])
    expect(doctor).to be_ok
    expect(doctor.summary).to eq("Everything looks good.")
  end

  it "fails when rspack.config.mjs is missing" do
    set_up_complete_app
    @root.join("rspack.config.mjs").delete
    expect(check("rspack.config.mjs").status).to eq(:error)
    expect(check("rspack.config.mjs").hint).to include("rspack:install")
  end

  it "fails on a config that does not write the manifest the view helpers read" do
    set_up_complete_app
    write("rspack.config.mjs", "export default {};\n")
    expect(check("rspack.config.mjs").status).to eq(:error)
    expect(check("rspack.config.mjs").detail).to include(".rspack-manifest.json")
    expect(check("rspack.config.mjs").hint).to include("rspack:install")
  end

  it "fails on Rspack 1, which the generated config does not support" do
    set_up_complete_app
    install_package("@rspack/core", version: "1.7.12")
    expect(check("@rspack/core").status).to eq(:error)
    expect(check("@rspack/core").detail).to eq("1.7.12, but rspack_rails needs Rspack 2")
    expect(check("@rspack/core").hint).to include("@rspack/core@^2")
  end

  it "warns about a newer Rspack major than rspack_rails is tested with" do
    set_up_complete_app
    install_package("@rspack/dev-server", version: "3.0.0-beta.1")
    expect(check("@rspack/dev-server").status).to eq(:warn)
    expect(check("@rspack/dev-server").detail).to include("tested with Rspack 2")
  end

  it "reports an empty directory as failing" do
    expect(doctor).not_to be_ok
    expect(check("rspack.config.mjs").status).to eq(:error)
    expect(check("@rspack/core").hint).to eq("Run `npm install --save-dev @rspack/core@^2`")
  end

  it "flags a Node.js version rspack does not support" do
    set_up_complete_app
    node = check("Node.js", node_version: "v20.18.0")
    expect(node.status).to eq(:error)
    expect(node.detail).to include("^20.19.0 || >=22.12.0")
  end

  it "reports a missing node binary" do
    allow(Open3).to receive(:capture2).and_raise(Errno::ENOENT)
    expect(described_class.new(@root, config: config, dev_server: dev_server).checks.first.detail)
      .to eq("not found")
  end

  it "lists every entry point and reports the ones not built" do
    set_up_complete_app
    write("app/javascript/entrypoints/admin.js")
    expect(check("Entry points").detail).to eq("application, admin")
    build = check("Build output")
    expect(build.status).to eq(:warn)
    expect(build.detail).to eq("not built yet: admin")
    write_build(application: { js: %w[application-1a2b3c4d.js] }, admin: { js: %w[admin-5e6f7a8b.js] })
    expect(check("Build output").status).to eq(:ok)
  end

  it "warns about what is left of importmap: its config and the stimulus-loading index" do
    set_up_complete_app
    expect(doctor.checks.map(&:name)).not_to include("Importmap")
    write("config/importmap.rb", %(pin "application"\n))
    write("app/javascript/controllers/index.js",
          %(import { eagerLoadControllersFrom } from "@hotwired/stimulus-loading"\n))
    importmap = check("Importmap")
    expect(importmap.status).to eq(:warn)
    expect(importmap.detail).to include("config/importmap.rb", "@hotwired/stimulus-loading")
    expect(Array(importmap.hint).join).to include("rspack:migrate")
    @root.join("config/importmap.rb").delete
    write("app/javascript/controllers/index.js", "// registers through rspack\n")
    expect(doctor.checks.map(&:name)).not_to include("Importmap")
  end

  it "warns when importmap tags are still in the layout" do
    set_up_complete_app
    write("app/views/layouts/application.html.erb", "<%= javascript_importmap_tags %>")
    expect(check("Layout").status).to eq(:warn)
  end

  it "accepts a Slim layout" do
    set_up_complete_app
    @root.join("app/views/layouts/application.html.erb").delete
    write("app/views/layouts/application.html.slim", "head\n  = rspack_javascript_tag \"application\"\n")
    expect(check("Layout").status).to eq(:ok)
  end

  it "finds rspack_javascript_tag in any layout" do
    set_up_complete_app
    write("app/views/layouts/application.html.erb", "<%= yield %>")
    write("app/views/layouts/admin.html.erb", '<%= rspack_javascript_tag "admin" %>')
    expect(check("Layout").detail).to eq("admin.html.erb uses rspack_javascript_tag")
  end

  it "names every layout with the tag, with a plural verb" do
    set_up_complete_app
    write("app/views/layouts/application.html.erb", '<%= rspack_javascript_tag "application" %>')
    write("app/views/layouts/admin.html.erb", '<%= rspack_javascript_tag "admin" %>')
    expect(check("Layout").detail).to eq("application.html.erb, admin.html.erb use rspack_javascript_tag")
  end

  it "suggests the tag in the layout's syntax" do
    write("app/views/layouts/application.html.haml", "%head\n")
    expect(check("Layout").hint).to start_with('Add = rspack_javascript_tag "application" to')
  end

  it "warns when extracted CSS is built but not linked" do
    set_up_complete_app
    expect(check("Stylesheet")).to be_nil
    write_build(application: { js: %w[application-1a2b3c4d.js], css: %w[application-5e6f7a8b.css] })
    expect(check("Stylesheet").status).to eq(:warn)
    write("app/views/layouts/application.html.erb", '<%= rspack_stylesheet_tag "application" %>')
    expect(check("Stylesheet").status).to eq(:ok)
  end

  it "warns when .gitignore does not list public/rspack" do
    set_up_complete_app
    expect(doctor.checks.map(&:name)).not_to include(".gitignore")
    write(".gitignore", "/log\n")
    expect(check(".gitignore").status).to eq(:warn)
    write(".gitignore", "/log\n/public/rspack\n")
    expect(doctor.checks.map(&:name)).not_to include(".gitignore")
  end

  it "warns when bin/dev is missing, does not start Procfile.dev or is not executable" do
    set_up_complete_app
    expect(check("bin/dev").status).to eq(:ok)
    @root.join("bin/dev").chmod(0o644)
    expect(check("bin/dev").hint).to include("chmod +x")
    write("bin/dev", "#!/usr/bin/env ruby\nexec \"rails\", \"server\"\n")
    expect(check("bin/dev").detail).to include("Procfile.dev")
    @root.join("bin/dev").delete
    expect(check("bin/dev").detail).to eq("missing")
  end

  describe "#fix!" do
    it "makes bin/dev executable again" do
      set_up_complete_app
      @root.join("bin/dev").chmod(0o644)
      expect(doctor.fix!).to eq(["bin/dev"])
      expect(@root.join("bin/dev")).to be_executable
    end

    it "writes bin/dev when it is missing or does not start Procfile.dev" do
      set_up_complete_app
      @root.join("bin/dev").delete
      d = doctor
      expect(d.fix!).to eq(["bin/dev"])
      expect(@root.join("bin/dev").read).to include("foreman start -f Procfile.dev")
      expect(@root.join("bin/dev")).to be_executable
      expect(d.checks.find { |c| c.name == "bin/dev" }.status).to eq(:ok)
    end

    it "sets the js process of Procfile.dev, keeping the other lines" do
      set_up_complete_app
      write("Procfile.dev", "web: bin/rails server\njs: yarn build:watch\ncss: bin/rails tailwindcss:watch\n")
      expect(doctor.fix!).to eq(["Procfile.dev"])
      expect(@root.join("Procfile.dev").read)
        .to eq("web: bin/rails server\njs: npm run dev\ncss: bin/rails tailwindcss:watch\n")
    end

    it "adds a js process, or creates Procfile.dev" do
      set_up_complete_app
      write("Procfile.dev", "web: bin/rails server")
      doctor.fix!
      expect(@root.join("Procfile.dev").read).to eq("web: bin/rails server\njs: npm run dev\n")
      @root.join("Procfile.dev").delete
      doctor.fix!
      expect(@root.join("Procfile.dev").read).to end_with("js: npm run dev\n")
      expect(@root.join("Procfile.dev").read).to start_with("web: ")
    end

    describe "packages and lockfile" do
      before { allow_any_instance_of(RspackRails::Doctor::Context).to receive(:system).and_return(true) }

      def commands
        calls = []
        allow_any_instance_of(RspackRails::Doctor::Context).to receive(:system) do |_, env, command, **options|
          calls << [env, command, options]
          true
        end
        yield
        calls
      end

      it "installs every missing or older @rspack package with one command" do
        set_up_complete_app
        FileUtils.rm_rf(@root.join("node_modules/@rspack/cli"))
        install_package("@rspack/core", version: "1.7.0")
        calls = commands { expect(doctor.fix!).to eq(["@rspack/cli", "@rspack/core"]) }
        expect(calls).to eq([[{ "NODE_ENV" => "development" },
                              "npm install --save-dev @rspack/cli@^2 @rspack/core@^2", { chdir: @root.to_s }]])
      end

      it "installs the dependencies to create the lockfile a Docker build needs" do
        set_up_complete_app
        write("Dockerfile", "FROM node\nRUN npm ci\n")
        calls = commands { doctor.fix! }
        expect(calls.map { |_, command, _| command }).to include("npm install")
      end

      it "raises with the command that failed" do
        set_up_complete_app
        FileUtils.rm_rf(@root.join("node_modules/@rspack/cli"))
        allow_any_instance_of(RspackRails::Doctor::Context).to receive(:system).and_return(false)
        expect { doctor.fix! }.to raise_error(RspackRails::Error, "npm install --save-dev @rspack/cli@^2 failed")
      end

      it "cannot fix a missing Node.js" do
        set_up_complete_app
        expect(doctor(node_version: nil).fix!).to eq([])
      end
    end

    it "fixes nothing in an app that is fine" do
      set_up_complete_app
      expect(doctor.fix!).to eq([])
    end
  end

  it "warns when a Dockerfile is there but the package manager has no lockfile" do
    set_up_complete_app
    expect(doctor.checks.map(&:name)).not_to include("Lockfile")
    write("Dockerfile", "FROM node\nRUN npm ci\n")
    lockfile = check("Lockfile")
    expect(lockfile.status).to eq(:warn)
    expect(lockfile.hint).to include("npm install")
    write("package-lock.json", "{}")
    expect(check("Lockfile").status).to eq(:ok)
  end

  it "fails when the Dockerfile cannot run rspack" do
    set_up_complete_app
    write("Dockerfile", File.read(File.expand_path("fixtures/rails/Dockerfile", __dir__)))
    dockerfile = check("Dockerfile")
    expect(dockerfile.status).to eq(:error)
    expect(dockerfile.hint).to include("npm ci")
    write("Dockerfile", "FROM node\nRUN npm ci\n")
    expect(check("Dockerfile").status).to eq(:ok)
  end

  it "warns when the dev container lacks Node.js or the dev server port" do
    set_up_complete_app
    write(".devcontainer/devcontainer.json", File.read(File.expand_path("fixtures/rails/devcontainer.json", __dir__)))
    expect(check("Dev container").status).to eq(:warn)
    write(".devcontainer/devcontainer.json", %({ "features": { "ghcr.io/devcontainers/features/node:1": {} },
                                                 "forwardPorts": [3000, 3036] }))
    expect(check("Dev container").status).to eq(:ok)
  end

  it "warns when the dev server is not running" do
    set_up_complete_app
    allow(dev_server).to receive(:running?).and_return(false)
    expect(check("Dev server").detail).to eq("not running at http://localhost:3036")
  end

  it "prints a report with hints" do
    io = StringIO.new
    doctor.report(io)
    expect(io.string).to include("✗ rspack.config.mjs: missing\n    → Run `bin/rails rspack:install`")
  end

  it "warns about leftover Webpacker helpers and where they are" do
    write("config/webpacker.yml")
    write("app/views/layouts/application.html.erb", %(<%= javascript_pack_tag "application" %>\n))
    webpacker = check("Webpacker")
    expect(webpacker.status).to eq(:warn)
    expect(webpacker.detail).to include("config/webpacker.yml", "1 pack helper call(s) in 1 file(s)")
    expect(webpacker.hint).to include(
      a_string_including("application.html.erb:1 javascript_pack_tag -> rspack_javascript_tag")
    )
  end

  it "has no Webpacker check without Webpacker" do
    expect(check("Webpacker")).to be_nil
  end
end
