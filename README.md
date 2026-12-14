# Aria2Flow

A modern, native macOS SwiftUI client for **aria2** built with Swift 6—designed from day one for both **remote HTTPS/WSS servers with complex passphrases** and **local `aria2c` daemons**.

## Highlights

- **First-class HTTPS & Passphrase Support:**
  - Dual transport engine (`URLSession` + `URLSessionWebSocketTask`, zero third-party networking libraries).
  - **Auto (WSS → HTTPS)** mode tries WebSocket push events first and transparently falls back to HTTPS JSON-RPC when reverse proxies (nginx, Caddy, Cloudflare Tunnel, NAS) block WebSocket upgrades.
  - Sends `--rpc-secret` strictly inside JSON-RPC `params` (never unencoded in URL userinfo), supporting any special characters and portless `https://aria2.example.com/jsonrpc` URLs.
  - Separate **Reverse Proxy Auth** (HTTP Basic, Bearer, or custom headers like Cloudflare Access).
  - Per-server **TLS Policy** (System Trust, Leaf Certificate SHA-256 Pinning, or opt-in LAN Self-Signed).
  - Hybrid credential storage: automatically uses **macOS Keychain** for certificate-signed builds (Apple Developer ID / local cert) and an owner-only `0600` private credentials file for ad-hoc (`$0`) open-source builds so updates never trigger Keychain prompts.
- **Native macOS UI (SwiftUI, macOS 14+):**
  - Unified `NavigationSplitView` + Comfortable/Compact download list + collapsible `.inspector` (Swift Charts live speed sparkline, Canvas piece bitfield map, selective torrent file checkboxes, BitTorrent peers/trackers, and editable per-task options).
  - **Menu Bar Companion (`MenuBarExtra`)** showing live download speed, quick-paste URL input, and one-click pause/resume.
  - **Remote-to-Local Path Mapping:** Map remote NAS paths (e.g. `/mnt/pool1/media/aria2`) to local SMB/NFS mounts (`/Volumes/Media/aria2`) so **Reveal in Finder** works for remote servers too.
  - Drag-and-drop `.torrent`, `.metalink`, magnet links, and URLs.
  - English & Simplified Chinese (`简体中文`) UI.
- **Full aria2 Control:**
  - Add batch URLs/magnets, `.torrent`, and `.metalink`; pause/resume (single & all), force-remove, retry failed downloads, purge stopped records, and edit live global/per-task options + one-click public BitTorrent tracker list fetch.
  - Optional managed local `aria2c` daemon with session persistence.
- **Auto-Updates:**
  - Integrated **Sparkle 2** updater (EdDSA signed appcast via GitHub Releases/Pages) + **Homebrew Cask** formula ([aria2flow.rb](Packaging/Homebrew/aria2flow.rb)).

## Build & Run

Requirements: macOS 14+ and Swift 6 / Xcode.

```bash
# Run unit tests
swift test

# Build Aria2Flow.app bundle (with embedded Sparkle.framework & icon)
chmod +x scripts/build-app.sh
./scripts/build-app.sh

# Launch the built macOS app
open dist/Aria2Flow.app
```

## Architecture

- `Sources/Aria2Core` — Pure Swift 6 library with zero UI dependencies (`Aria2Client`, `AutoAria2Transport`, `RPCURLBuilder`, `TLSSessionDelegate`, `KeychainSecretStore`, `LocalAria2Manager`).
- `Sources/Aria2Flow` — Native macOS SwiftUI application (`AppStore`, `ContentView`, `InspectorView`, `ServerEditorSheet`, `MenuBarView`, `SettingsView`, Sparkle 2 integration).
- `Tests/Aria2CoreTests` — Swift Testing suite covering URL normalization, HTTPS + special-character passphrases, proxy auth headers, WSS→HTTPS fallback, bitfield decoding, path mapping, and secret isolation.

## License

Licensed under the [GNU General Public License v3.0](LICENSE).
