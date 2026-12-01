# frozen_string_literal: true

require "tmpdir"
require "rspack_rails"
require "rspack_rails/rake_tasks"

RSpec.describe RspackRails::RakeTasks do
  let(:package_manager) { instance_double(RspackRails::PackageManager, install_command: "yarn install") }

  it "installs devDependencies even when NODE_ENV is production in the shell" do
    allow(described_class).to receive(:system).and_return(true)

    described_class.install_dependencies!(package_manager, root: "/app")

    expect(described_class).to have_received(:system)
      .with({ "NODE_ENV" => "development" }, "yarn install", chdir: "/app")
  end

  it "raises with the command that failed" do
    allow(described_class).to receive(:system).and_return(false)

    expect { described_class.install_dependencies!(package_manager, root: "/app") }
      .to raise_error(RspackRails::Error, "yarn install failed")
  end

  describe ".analyze!" do
    around do |example|
      Dir.mktmpdir do |dir|
        @root = Pathname(dir)
        example.run
      end
    end

    let(:package_manager) do
      RspackRails::PackageManager.new(@root)
    end

    def write(path, content = "")
      file = @root.join(path)
      file.dirname.mkpath
      file.write(content)
    end

    # A build that writes the report, as Rsdoctor does.
    def stub_build(report: true)
      allow(described_class).to receive(:system) do |*|
        write(described_class::REPORT, "<html>") if report
        true
      end
    end

    it "raises when the config does not load Rsdoctor" do
      write("rspack.config.mjs", "export default {}")
      expect { described_class.analyze!(package_manager, root: @root) }
        .to raise_error(RspackRails::Error, /does not load Rsdoctor/)
    end

    it "installs the plugin when it is missing, builds for production with Rsdoctor and returns the report" do
      write("rspack.config.mjs", "new rsdoctor.RsdoctorRspackPlugin()")
      stub_build
      report = described_class.analyze!(package_manager, root: @root)
      expect(report).to eq(@root.join("tmp/rsdoctor/rsdoctor-report.html"))
      expect(described_class).to have_received(:system)
        .with({ "NODE_ENV" => "development" }, "npm install --save-dev @rsdoctor/rspack-plugin", chdir: @root)
      expect(described_class).to have_received(:system)
        .with({ "RSDOCTOR" => "true", "NODE_ENV" => "production" }, "npm run build", chdir: @root)
    end

    it "does not install the plugin when it is there, and drops the build fingerprint" do
      write("rspack.config.mjs", "RsdoctorRspackPlugin")
      write("node_modules/@rsdoctor/rspack-plugin/package.json", "{}")
      write(RspackRails::BuildFingerprint::PATH, "abc")
      stub_build
      described_class.analyze!(package_manager, root: @root)
      expect(described_class).to have_received(:system).once
      expect(@root.join(RspackRails::BuildFingerprint::PATH)).not_to exist
    end

    it "raises when the build wrote no report" do
      write("rspack.config.mjs", "RsdoctorRspackPlugin")
      write("node_modules/@rsdoctor/rspack-plugin/package.json", "{}")
      stub_build(report: false)
      expect { described_class.analyze!(package_manager, root: @root) }
        .to raise_error(RspackRails::Error, /wrote no report/)
    end
  end
end
