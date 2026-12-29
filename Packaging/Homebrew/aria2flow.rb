cask "aria2flow" do
  version "1.0.1"
  sha256 "227cf05e2729c88cd50c8e1a65859fe8325a630a4a0b41a42a7378e8477924a4"

  url "https://downloads.fresnelworks.com/aria2flow/Aria2Flow-#{version}-arm64.dmg"
  name "Aria2Flow"
  desc "Modern native macOS client for local and remote HTTPS/WSS aria2 servers"
  homepage "https://fresnelworks.com/aria2flow"

  livecheck do
    url "https://fresnelworks.com/aria2flow/appcast.json"
    strategy :json do |json|
      json["version"]
    end
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Aria2Flow.app"

  zap trash: [
    "~/Library/Application Support/Aria2Flow",
    "~/Library/Caches/com.fresnelworks.aria2flow",
    "~/Library/Preferences/com.fresnelworks.aria2flow.plist",
    "~/Library/Saved Application State/com.fresnelworks.aria2flow.savedState",
  ]
end
