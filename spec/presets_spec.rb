# frozen_string_literal: true

require "json"
require "rspack_rails"
require "rspack_rails/presets"

RSpec.describe RspackRails::Presets do
  describe ".parse" do
    it "splits on commas and spaces, once per name" do
      expect(described_class.parse("hotwire, typescript hotwire")).to eq(%w[hotwire typescript])
      expect(described_class.parse(%w[typescript])).to eq(%w[typescript])
      expect(described_class.parse(nil)).to eq([])
      expect(described_class.parse("")).to eq([])
    end

    it "raises on a name that is not a preset" do
      expect { described_class.parse("typescript,react") }
        .to raise_error(RspackRails::Error, "Unknown preset react. Presets: typescript, hotwire, tailwind")
    end
  end

  describe ".packages" do
    it "adds Turbo and Stimulus as dependencies and TypeScript as a development package" do
      expect(described_class.packages(%w[hotwire]))
        .to eq(dependencies: %w[@hotwired/turbo-rails @hotwired/stimulus], dev: [])
      expect(described_class.packages(%w[typescript])).to eq(dependencies: [], dev: %w[typescript])
      expect(described_class.packages([])).to eq(dependencies: [], dev: [])
    end
  end

  describe ".files" do
    it "writes nothing without a preset" do
      expect(described_class.files([])).to eq({})
    end

    it "writes an entry and tsconfig.json for TypeScript" do
      expect(described_class.files(%w[typescript]).keys).to eq(%w[app/javascript/application.ts tsconfig.json])
    end

    it "keeps the paths alias and isolatedModules the guide describes" do
      options = JSON.parse(described_class.files(%w[typescript])["tsconfig.json"])["compilerOptions"]
      expect(options["paths"]).to eq("@/*" => ["./app/javascript/*"])
      expect(options["isolatedModules"]).to be(true)
    end

    it "writes an entry that imports Turbo and the controllers, and the controllers, for Hotwire" do
      files = described_class.files(%w[hotwire])
      expect(files.keys).to eq(%w[app/javascript/application.js app/javascript/controllers/application.js
                                  app/javascript/controllers/index.js
                                  app/javascript/controllers/hello_controller.js])
      expect(files["app/javascript/application.js"])
        .to include('import "@hotwired/turbo-rails"', 'import "./controllers"')
      expect(files["app/javascript/controllers/index.js"])
        .to eq(File.read(File.expand_path("../lib/install/controllers_index.js", __dir__)))
    end

    it "writes TypeScript files for Hotwire with TypeScript, with the one entry" do
      files = described_class.files(%w[hotwire typescript])
      expect(files.keys).to include("app/javascript/application.ts", "app/javascript/controllers/application.ts",
                                    "app/javascript/controllers/hello_controller.ts", "tsconfig.json")
      expect(files.keys).not_to include("app/javascript/application.js")
      expect(files["app/javascript/application.ts"]).to include("turbo-rails")
    end
  end

  describe "Tailwind CSS" do
    let(:config) { File.read(File.expand_path("../lib/install/rspack.config.mjs", __dir__)) }

    it "adds tailwindcss and its loader as development packages" do
      expect(described_class.packages(%w[tailwind])).to eq(dependencies: [], dev: %w[tailwindcss @tailwindcss/webpack])
      expect(described_class.packages(%w[typescript tailwind])[:dev])
        .to eq(%w[typescript tailwindcss @tailwindcss/webpack])
    end

    it "writes the stylesheet and an entry that imports it" do
      files = described_class.files(%w[tailwind])
      expect(files.keys).to eq(%w[app/javascript/application.js app/javascript/application.css])
      expect(files["app/javascript/application.js"]).to end_with(%(import "./application.css"\n))
      expect(files["app/javascript/application.css"]).to start_with('@import "tailwindcss";')
    end

    it "imports the stylesheet from the entry another preset writes" do
      files = described_class.files(%w[hotwire typescript tailwind])
      expect(files["app/javascript/application.ts"])
        .to include("turbo-rails").and end_with(%(import "./application.css"\n))
      expect(files.keys).not_to include("app/javascript/application.js")
    end

    it "adds the loader to the CSS rule of the generated config, once" do
      updated = described_class.tailwind_config(config)
      expect(updated).to include('use: [{ loader: "@tailwindcss/webpack", options: { base: root } }],')
      expect(described_class.tailwind_config(updated)).to eq(updated)
      expect(described_class.tailwind_config("export default {}")).to be_nil
    end
  end

  describe ".scripts" do
    it "adds the typecheck script with TypeScript only" do
      expect(described_class.scripts(%w[typescript])).to eq("typecheck" => "tsc --noEmit")
      expect(described_class.scripts(%w[hotwire])).to eq({})
    end
  end

  describe ".gem_command" do
    it "adds turbo-rails for Hotwire unless the Gemfile has it" do
      expect(described_class.gem_command(%w[hotwire], %(gem "rails"\n))).to eq("bundle add turbo-rails")
      expect(described_class.gem_command(%w[hotwire], nil)).to eq("bundle add turbo-rails")
      expect(described_class.gem_command(%w[hotwire], %(gem "turbo-rails"\n))).to be_nil
      expect(described_class.gem_command(%w[hotwire], %(  gem 'turbo-rails', "~> 2.0"\n))).to be_nil
      expect(described_class.gem_command(%w[typescript], %(gem "rails"\n))).to be_nil
    end
  end
end
