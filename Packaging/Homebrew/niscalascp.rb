cask "niscalascp" do
  version "1.8.0"
  sha256 :no_check

  url "https://github.com/afifulh/NiscalaSCP/releases/download/v#{version}/NiscalaSCP-#{version}-arm64.dmg"
  name "NiscalaSCP"
  desc "Native macOS dual-pane file transfer client & SSH terminal inspired by WinSCP"
  homepage "https://github.com/afifulh/NiscalaSCP"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "NiscalaSCP.app"

  zap trash: [
    "~/Library/Application Support/NiscalaSCP",
    "~/Library/Preferences/com.niscala.scp.plist",
  ]
end
