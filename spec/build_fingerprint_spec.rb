# frozen_string_literal: true

require "tmpdir"
require "rspack_rails"
require "rspack_rails/build_fingerprint"

RSpec.describe RspackRails::BuildFingerprint do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = Pathname(dir)
      example.run
    end
  end

  def write(path, content = "")
    file = @root.join(path)
    file.dirname.mkpath
    file.write(content)
  end

  def fingerprint(env = {})
    described_class.new(@root, env: env)
  end

  before do
    write("app/javascript/application.js", "console.log(1)")
    write("package.json", "{}")
  end

  it "is stable while the inputs do not change" do
    expect(fingerprint.current).to eq(fingerprint.current)
  end

  it "changes with a source file, a view, a config file or a lockfile" do
    before_change = fingerprint.current
    {
      "app/javascript/application.js" => "console.log(2)",
      "app/views/home/index.html.erb" => "<div class='p-4'>",
      "rspack.config.mjs" => "export default {}",
      "yarn.lock" => "x"
    }.each do |path, content|
      write(path, content)
      expect(fingerprint.current).not_to eq(before_change), path
      before_change = fingerprint.current
    end
  end

  it "changes with RAILS_ENV and NODE_ENV" do
    expect(fingerprint("RAILS_ENV" => "production").current).not_to eq(fingerprint("RAILS_ENV" => "test").current)
    expect(fingerprint("NODE_ENV" => "production").current).not_to eq(fingerprint.current)
  end

  it "ignores files outside the inputs" do
    before_change = fingerprint.current
    write("log/development.log", "noise")
    write("public/rspack/application.js", "built")
    expect(fingerprint.current).to eq(before_change)
  end

  it "changes with Ruby files Tailwind CSS scans, in an app that uses it" do
    write("package.json", '{"devDependencies":{"tailwindcss":"^4"}}')
    paths = %w[app/models/badge.rb app/controllers/home_controller.rb lib/classes.rb config/initializers/forms.rb]
    paths.each do |path|
      before_change = fingerprint.current
      write(path, "'p-4'")
      expect(fingerprint.current).not_to eq(before_change), path
    end
  end

  it "ignores those files without Tailwind CSS" do
    before_change = fingerprint.current
    write("app/models/badge.rb", "'p-4'")
    expect(fingerprint.current).to eq(before_change)
  end

  describe "#fresh?" do
    it "is false before any build" do
      expect(fingerprint).not_to be_fresh
    end

    it "is true after a build stored the digest" do
      write(RspackRails::Manifest::PATH, "{}")
      fingerprint.store!(fingerprint.current)
      expect(fingerprint).to be_fresh
    end

    it "is false once an input changed" do
      write(RspackRails::Manifest::PATH, "{}")
      fingerprint.store!(fingerprint.current)
      write("app/javascript/application.js", "changed")
      expect(fingerprint).not_to be_fresh
    end

    it "is false when the build output was removed" do
      fingerprint.store!(fingerprint.current)
      expect(fingerprint).not_to be_fresh
    end
  end
end
