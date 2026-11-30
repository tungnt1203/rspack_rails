# frozen_string_literal: true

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
end
