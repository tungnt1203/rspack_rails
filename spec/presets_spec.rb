# frozen_string_literal: true

require "json"
require "rspack_rails"
require "rspack_rails/presets"

RSpec.describe RspackRails::Presets do
  let(:config) { File.read(File.expand_path("../lib/install/rspack.config.mjs", __dir__)) }

  describe ".parse" do
    it "splits on commas and spaces, once per name" do
      expect(described_class.parse("react, typescript react")).to eq(%w[react typescript])
      expect(described_class.parse(%w[react typescript])).to eq(%w[react typescript])
      expect(described_class.parse(nil)).to eq([])
      expect(described_class.parse("")).to eq([])
    end

    it "raises on a name that is not a preset" do
      expect { described_class.parse("react,vuee") }
        .to raise_error(RspackRails::Error, "Unknown preset vuee. Presets: react, typescript")
    end
  end

  describe ".packages" do
    it "adds React and its refresh plugin" do
      expect(described_class.packages(%w[react]))
        .to eq(dependencies: %w[react react-dom], dev: %w[@rspack/plugin-react-refresh react-refresh])
    end

    it "adds the React types only with TypeScript" do
      expect(described_class.packages(%w[typescript])).to eq(dependencies: [], dev: %w[typescript])
      expect(described_class.packages(%w[react typescript])[:dev]).to include("typescript", "@types/react")
    end
  end

  describe ".files" do
    it "writes a JavaScript entry and a component for React" do
      expect(described_class.files(%w[react]).keys)
        .to eq(%w[app/javascript/application.jsx app/javascript/components/Hello.jsx])
    end

    it "writes a TypeScript entry and tsconfig.json for TypeScript" do
      expect(described_class.files(%w[typescript]).keys).to eq(%w[app/javascript/application.ts tsconfig.json])
    end

    it "writes .tsx files and a react-jsx tsconfig.json for both" do
      files = described_class.files(%w[react typescript])
      expect(files.keys).to eq(%w[app/javascript/application.tsx app/javascript/components/Hello.tsx tsconfig.json])
      expect(JSON.parse(files["tsconfig.json"]).dig("compilerOptions", "jsx")).to eq("react-jsx")
    end

    it "writes no files without a preset, and no jsx setting without React" do
      expect(described_class.files([])).to eq({})
      options = JSON.parse(described_class.files(%w[typescript])["tsconfig.json"])["compilerOptions"]
      expect(options).not_to have_key("jsx")
    end

    it "keeps the paths alias the guide describes" do
      paths = JSON.parse(described_class.files(%w[typescript])["tsconfig.json"]).dig("compilerOptions", "paths")
      expect(paths).to eq("@/*" => ["./app/javascript/*"])
    end
  end

  describe ".scripts" do
    it "adds typecheck with TypeScript only" do
      expect(described_class.scripts(%w[typescript])).to eq("typecheck" => "tsc --noEmit")
      expect(described_class.scripts(%w[react])).to eq({})
    end
  end

  describe ".react_config" do
    it "adds React Fast Refresh to the config rspack:install writes" do
      updated = described_class.react_config(config)
      expect(updated).to include('import { ReactRefreshRspackPlugin } from "@rspack/plugin-react-refresh";')
      expect(updated).to include('react: { runtime: "automatic", development: !isProduction, refresh: isDevServer }')
      expect(updated)
        .to include("plugins: [isDevServer && new ReactRefreshRspackPlugin(), imagesPlugin(), manifestPlugin()],")
    end

    it "is idempotent" do
      once = described_class.react_config(config)
      expect(described_class.react_config(once)).to eq(once)
    end

    it "returns nil when the config no longer has the generated lines" do
      expect(described_class.react_config("export default {}")).to be_nil
    end
  end
end
