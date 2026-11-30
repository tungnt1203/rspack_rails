# frozen_string_literal: true

require "tmpdir"

RSpec.describe RspackRails::PackageManager do
  def detect_with(*files)
    Dir.mktmpdir do |dir|
      files.each { |f| File.write(File.join(dir, f), "") }
      return described_class.detect(dir)
    end
  end

  it "defaults to npm" do
    expect(detect_with.name).to eq(:npm)
  end

  {
    "bun.lock" => :bun, "bun.lockb" => :bun, "yarn.lock" => :yarn,
    "pnpm-lock.yaml" => :pnpm, "package-lock.json" => :npm
  }.each do |lockfile, manager|
    it "detects #{manager} from #{lockfile}" do
      expect(detect_with(lockfile).name).to eq(manager)
    end
  end

  it "installs from the lockfile and knows its name" do
    expect(detect_with.frozen_install_command).to eq("npm ci")
    expect(detect_with.lockfile).to eq("package-lock.json")
    expect(detect_with("bun.lockb").lockfile).to eq("bun.lockb")
    expect(detect_with("pnpm-lock.yaml").frozen_install_command).to eq("pnpm install --frozen-lockfile")
  end

  it "builds commands for the detected manager" do
    pm = detect_with("yarn.lock")
    expect(pm.install_command).to eq("yarn install")
    expect(pm.add_command("@hotwired/stimulus")).to eq("yarn add @hotwired/stimulus")
    expect(pm.run_command("build")).to eq("yarn run build")
    expect(pm.add_dev_command("@rspack/cli", "@rspack/core")).to eq("yarn add --dev @rspack/cli @rspack/core")
  end

  describe "#available?" do
    around do |example|
      Dir.mktmpdir do |bin|
        @bin = bin
        original = ENV.fetch("PATH", nil)
        ENV["PATH"] = bin
        example.run
      ensure
        ENV["PATH"] = original
      end
    end

    it "is false when the executable is not on PATH" do
      manager = detect_with("yarn.lock")
      expect(manager).not_to be_available
      expect(manager.detected_from).to eq("detected from yarn.lock")
    end

    it "is true when the executable is on PATH" do
      File.write(File.join(@bin, "yarn"), "#!/bin/sh\n")
      File.chmod(0o755, File.join(@bin, "yarn"))
      expect(detect_with("yarn.lock")).to be_available
    end
  end
end
