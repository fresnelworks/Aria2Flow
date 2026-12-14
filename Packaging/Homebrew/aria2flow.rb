cask "aria2flow" do
  version "0.1.0"
  sha256 "REPLACE_WITH_RELEASE_ZIP_SHA256"

  url "https://github.com/natelindev/Aria2Flow/releases/download/v#{version}/Aria2Flow-#{version}.zip"
  name "Aria2Flow"
  desc "Modern native macOS SwiftUI client for local and remote HTTPS/WSS aria2 servers"
  homepage "https://github.com/natelindev/Aria2Flow"

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Aria2Flow.app"

  zap trash: [
    "~/Library/Application Support/Aria2Flow",
    "~/Library/Preferences/io.github.natelindev.Aria2Flow.plist",
  ]
end
