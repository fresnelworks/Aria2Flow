cask "aria2flow" do
  version "0.1.0"
  sha256 "e1c56649db178bb482d93bcfb82e3b7d8be4ec3e08a0c0387fbc02bd3c348ee6"

  url "https://github.com/natelindev/Aria2Flow/releases/download/v#{version}/Aria2Flow-#{version}.zip"
  name "Aria2Flow"
  desc "Native SwiftUI client for local and remote HTTPS/WSS aria2 servers"
  homepage "https://github.com/natelindev/Aria2Flow"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Aria2Flow.app"

  zap trash: [
    "~/Library/Application Support/Aria2Flow",
    "~/Library/Preferences/io.github.natelindev.Aria2Flow.plist",
  ]
end
