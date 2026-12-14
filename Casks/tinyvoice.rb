cask "tinyvoice" do
  version :latest
  sha256 :no_check

  dmg_path = File.expand_path("../build/TinyVoice-with-model.dmg", __dir__)
  url "file://#{URI::DEFAULT_PARSER.escape(dmg_path, /[^a-zA-Z0-9_.~\/-]/)}"
  name "TinyVoice"
  desc "Offline dictation for Apple Silicon Macs"
  homepage "https://github.com/kanix0s/tinyvoice"

  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "TinyVoice.app"
end
