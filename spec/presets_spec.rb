# frozen_string_literal: true

require "json"
require "rspack_rails"
require "rspack_rails/presets"

RSpec.describe RspackRails::Presets do
  describe ".parse" do
    it "splits on commas and spaces, once per name" do
      expect(described_class.parse("typescript, typescript")).to eq(%w[typescript])
      expect(described_class.parse(%w[typescript])).to eq(%w[typescript])
      expect(described_class.parse(nil)).to eq([])
      expect(described_class.parse("")).to eq([])
    end

    it "raises on a name that is not a preset" do
      expect { described_class.parse("typescript,react") }
        .to raise_error(RspackRails::Error, "Unknown preset react. Presets: typescript")
    end
  end

  describe "TypeScript" do
    it "adds typescript as a development package" do
      expect(described_class.dev_packages(%w[typescript])).to eq(%w[typescript])
      expect(described_class.dev_packages([])).to eq([])
    end

    it "writes an entry and tsconfig.json" do
      expect(described_class.files(%w[typescript]).keys).to eq(%w[app/javascript/application.ts tsconfig.json])
      expect(described_class.files([])).to eq({})
    end

    it "keeps the paths alias and isolatedModules the guide describes" do
      options = JSON.parse(described_class.files(%w[typescript])["tsconfig.json"])["compilerOptions"]
      expect(options["paths"]).to eq("@/*" => ["./app/javascript/*"])
      expect(options["isolatedModules"]).to be(true)
    end

    it "adds the typecheck script" do
      expect(described_class.scripts(%w[typescript])).to eq("typecheck" => "tsc --noEmit")
      expect(described_class.scripts([])).to eq({})
    end
  end
end
