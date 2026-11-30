# frozen_string_literal: true

require "json"
require "tmpdir"
require "rspack_rails/webpacker"

RSpec.describe RspackRails::Webpacker do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = Pathname(dir)
      example.run
    end
  end

  let(:webpacker) { described_class.new(@root) }

  def write(path, content = "")
    file = @root.join(path)
    file.dirname.mkpath
    file.write(content)
  end

  it "finds nothing in a plain app" do
    write("package.json", JSON.generate(dependencies: { react: "^18" }))
    expect(webpacker).not_to be_detected
    expect(webpacker.helper_uses).to eq([])
  end

  it "detects the config files" do
    write("config/webpacker.yml")
    expect(webpacker).to be_detected
    expect(webpacker.configs).to eq(["config/webpacker.yml"])
  end

  it "detects the packages in dependencies and devDependencies" do
    write("package.json",
          JSON.generate(dependencies: { "@rails/webpacker" => "5" }, devDependencies: { shakapacker: "8" }))
    expect(webpacker.packages).to contain_exactly("@rails/webpacker", "shakapacker")
  end

  it "lists the pack helpers with file and line" do
    write("app/views/layouts/application.html.erb", <<~ERB)
      <head>
        <%= stylesheet_pack_tag "application" %>
      </head>
      <%= javascript_pack_tag "application" %> <%= image_pack_tag "images/logo.png" %>
    ERB
    write("app/views/home/index.html.erb", "<%= rspack_javascript_tag \"home\" %>")

    uses = webpacker.helper_uses.map { |use| [use.path, use.line, use.helper] }
    expect(uses).to eq([
                         ["app/views/layouts/application.html.erb", 2, "stylesheet_pack_tag"],
                         ["app/views/layouts/application.html.erb", 4, "javascript_pack_tag"],
                         ["app/views/layouts/application.html.erb", 4, "image_pack_tag"]
                       ])
  end

  it "prints a use with the helper that replaces it" do
    write("app/views/home/index.html.erb", %(<%= asset_pack_path "images/logo.png" %>))
    expect(webpacker.helper_uses.map(&:to_s))
      .to eq(["app/views/home/index.html.erb:1 asset_pack_path -> rspack_asset_path"])
  end

  it "maps every helper to an rspack_ one" do
    expect(described_class::HELPERS.values).to all(start_with("rspack_"))
  end
end
