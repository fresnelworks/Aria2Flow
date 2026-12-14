<div align="center">
  <img src="docs/assets/logo.png" alt="Aria2Flow macOS App Icon" width="96" height="96" />

  <h1>Aria2Flow</h1>

  <p>
    <strong>A modern, native macOS SwiftUI client for <code>aria2</code></strong><br />
    Built in Swift 6 with first-class <strong>HTTPS / WSS &amp; passphrase</strong> support, Minimal &amp; Full modes, and a lightweight Menu Bar companion.
  </p>

  <p>
    <strong>English</strong> &nbsp;·&nbsp; <a href="README.zh-CN.md">简体中文</a>
  </p>

  <p>
    <a href="https://github.com/natelindev/Aria2Flow/actions/workflows/ci.yml">
      <img src="https://github.com/natelindev/Aria2Flow/actions/workflows/ci.yml/badge.svg" alt="CI Status" />
    </a>
    <img src="https://img.shields.io/badge/macOS-14%2B-155EEF?logo=apple&logoColor=white" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-155EEF" alt="Universal Binary (arm64 + x86_64)" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6" />
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="GPL-3.0 License" />
    </a>
  </p>
</div>

---

<p align="center">
  <img src="docs/screenshots/full-mode.png" alt="Aria2Flow Full Review Mode on macOS showing live download throughput, translucent sidebar, and active transfers" width="100%" />
</p>

## Why Aria2Flow?

Most macOS `aria2` GUIs break when connecting to remote servers behind **HTTPS reverse proxies** (nginx, Caddy, Traefik, Cloudflare Tunnel, Synology/Unraid NAS) or when using **complex `--rpc-secret` passphrases** and **portless URLs** like `https://aria2.example.com/jsonrpc`.

**Aria2Flow** was designed from day one to solve remote HTTPS/WSS `aria2` workflows cleanly while feeling like a refined, distraction-free native macOS app.

| Feature | **Aria2Flow** | Aria2D | Web UIs (AriaNg) |
| :--- | :---: | :---: | :---: |
| Portless HTTPS / WSS URLs (`https://aria2.example.com/jsonrpc`) | **Yes** | No (requires explicit port) | Yes |
| Complex `--rpc-secret` passphrases (sent in JSON-RPC `params`) | **Yes** | Partial (URL-embedded) | Yes |
| **Auto (WSS → HTTPS)** fallback behind reverse proxies | **Yes** | No (WS/WSS only) | Manual |
| Separate Reverse Proxy Auth (Basic / Bearer / Custom Headers) | **Yes** | No | Browser-only |
| Per-server TLS Policy (System Trust / SHA-256 Pinning / Self-Signed) | **Yes** | Limited | Browser-only |
| Dual **Minimal** &amp; **Full Review** native macOS modes | **Yes** | Single window | Browser tab |
| Close to **Menu Bar** background mode (hides Dock icon) | **Yes** | Partial | No |
| Managed local `aria2c` daemon + remote NAS SMB path mapping | **Yes** | Local only | No |
| Native Swift 6 / SwiftUI Universal Binary (`arm64` + `x86_64`) | **Yes** | Legacy ObjC/Swift | Web |
| English &amp; Simplified Chinese (`简体中文`) | **Yes** | Yes | Yes |

---

## Screenshots

<table>
  <tr>
    <td width="46%" align="center" valign="top">
      <img src="docs/screenshots/minimal-mode.png" alt="Aria2Flow Minimal Mode compact floating window with drop zone and active downloads" width="100%" /><br />
      <strong>Minimal Mode (Default)</strong><br />
      <sub>Compact floating drop-zone for quick links, magnets, and active transfers.</sub>
    </td>
    <td width="54%" align="center" valign="top">
      <img src="docs/screenshots/add-server.png" alt="Aria2Flow Smart Auto-Detect Server dialog supporting HTTPS, WSS, and passphrases" width="100%" /><br />
      <strong>Zero-Friction HTTPS / WSS Auto-Detect</strong><br />
      <sub>Paste any URL (including <code>token:…@</code>) — protocol, port, and secret are parsed automatically.</sub>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <img src="docs/screenshots/settings-downloads.png" alt="Aria2Flow Human-Friendly Download Options in Settings" width="72%" /><br />
      <strong>Human-Friendly aria2 Options</strong><br />
      <sub>Clean <strong>Essentials</strong> controls for download folder, MB/s speed limits, connections, and one-click public BitTorrent trackers — plus searchable <strong>Advanced</strong> options.</sub>
    </td>
  </tr>
</table>

---

## Highlights

### First-Class Remote HTTPS / WSS & Security
- **Zero-dependency native networking:** Built purely on Apple `URLSession` and `URLSessionWebSocketTask` (no third-party networking frameworks).
- **Auto (WSS → HTTPS) transport:** Uses WebSocket push notifications when available and transparently falls back to HTTPS JSON-RPC when a reverse proxy blocks WebSocket upgrades.
- **Safe passphrase handling:** `--rpc-secret` is sent strictly inside JSON-RPC `params` (`token:<secret>`), never left exposed in URLs — full support for special characters (`@`, `/`, `:`, `%`, `#`, spaces).
- **Reverse Proxy Auth & Custom Headers:** Independently configure HTTP Basic, Bearer Token, or custom headers (e.g. `CF-Access-Client-Id` / `CF-Access-Client-Secret`).
- **Per-Server TLS Policy:** Choose System Trust, Leaf Certificate SHA-256 Pinning, or opt-in LAN Self-Signed certificates.
- **Zero Keychain prompts on open-source builds:** Uses a Hybrid Credential Store — macOS Keychain for Developer ID / certificate-signed builds, and an owner-only `0600` private credentials file (`credentials.json`, separated from `servers.json`) for ad-hoc open-source builds.

### Thoughtful Native macOS Experience
- **Two View Modes (`⌘\`):**
  - **Minimal Mode (default):** Compact window showing quick URL/magnet input, drag-and-drop zone, and active downloads only.
  - **Full Review Mode:** Translucent monochrome sidebar, live download/upload hero sparkline, virtualized `NSTableView`-backed download list (smooth even with hundreds of items), and collapsible Inspector (`⌥⌘I`) with piece bitfield map, selective torrent file checkboxes, peers, and per-task options.
  - Both modes independently remember your last resized window dimensions.
- **Menu Bar Background Mode:** By default, closing the main window (`⌘W`) hides the Dock icon and keeps Aria2Flow running quietly in the menu bar with live speed, quick-paste URL input, and one-click pause/resume. Configurable in **Settings → General**.
- **One-Click Failed Cleanup:** Clear all failed/removed entries in one click, with an optional **Also delete files** toggle that removes local partial downloads and `.aria2` control files.
- **Remote-to-Local Path Mapping:** Map remote NAS paths (e.g. `/mnt/media/downloads`) to local mounted SMB/NFS volumes (`/Volumes/Media/downloads`) so **Reveal in Finder** works for remote servers too.
- **Bilingual UI:** Full **English** and **简体中文** localization, switchable in one click.

### Local `aria2c` & Auto-Updates
- **Optional Managed Local Daemon:** Automatically discovers Homebrew `aria2c` (`/opt/homebrew/bin/aria2c` or `/usr/local/bin/aria2c`) with session persistence and one-click start/stop.
- **Auto-Updates:** Integrated **Sparkle 2** updater and **Homebrew Cask** definition ([`Packaging/Homebrew/aria2flow.rb`](Packaging/Homebrew/aria2flow.rb)).

---

## Installation

### Option 1: Download Release (Universal — Apple Silicon & Intel)
Download the latest Universal `.dmg` / `.app` from [**GitHub Releases**](https://github.com/natelindev/Aria2Flow/releases), drag **Aria2Flow.app** into `/Applications`, and launch.

> **Note for unsigned open-source builds:** On first launch, right-click **Aria2Flow.app** → **Open** (or run `xattr -dr com.apple.quarantine /Applications/Aria2Flow.app`).

### Option 2: Homebrew Cask
```bash
# Once published to tap / Homebrew Cask:
brew install --cask aria2flow
```

### Option 3: Build from Source
Requirements: **macOS 14+** and **Xcode / Swift 6**.

```bash
git clone https://github.com/natelindev/Aria2Flow.git
cd Aria2Flow

# Run unit tests (Swift Testing)
swift test

# Build native Aria2Flow.app (current architecture)
./scripts/build-app.sh

# Or build a Universal binary (Apple Silicon arm64 + Intel x86_64)
UNIVERSAL=1 ./scripts/build-app.sh

# Launch
open dist/Aria2Flow.app
```

---

## Connecting to a Remote HTTPS / WSS aria2 Server

1. Press **`⇧⌘N`** (or click **`+`** next to **Servers**) to open **Add Server**.
2. Paste your server endpoint in **Auto Detect** mode — any of these formats work out of the box:
   - `https://aria2.example.com/jsonrpc`
   - `wss://aria2.example.com/jsonrpc`
   - `https://token:your-secret@aria2.example.com/jsonrpc` *(secret is automatically extracted and stripped from the URL)*
   - `192.168.1.50:6800`
3. Enter your **RPC Secret / Passphrase** (if not pasted inline) and click **Detect & Save**.
4. Need Cloudflare Access, Basic Auth, TLS pinning, or NAS-to-SMB path mapping? Switch to the **Manual** tab at the top right.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘N` | Add Download (URLs, magnet links, `.torrent`, `.metalink`) |
| `⇧⌘N` | Add Server |
| `⌘\` | Toggle Minimal / Full Review Mode |
| `⌥⌘I` | Toggle Inspector Panel |
| `⌘P` | Pause / Resume Selected Download(s) |
| `⌘R` | Refresh Now |
| `⌘0` | Show Main Window |
| `⌘,` | Open Settings |
| `⌘W` | Close Main Window (keeps running in Menu Bar by default) |

---

## Architecture

- [`Sources/Aria2Core`](Sources/Aria2Core) — Pure Swift 6 library with zero UI dependencies (`Aria2Client`, `AutoAria2Transport`, `HTTPJSONRPCTransport`, `WebSocketJSONRPCTransport`, `RPCURLBuilder`, `TLSSessionDelegate`, `HybridSecretStore`, `LocalAria2Manager`, `LocalFileCleaner`, `TrackerListFetcher`).
- [`Sources/Aria2Flow`](Sources/Aria2Flow) — Native macOS SwiftUI application (`AppStore`, `MinimalView`, `ContentView`, `DownloadListView`, `InspectorView`, `ServerEditorSheet`, `SettingsView`, `MenuBarView`, `WindowModeConfigurator`, Sparkle 2 integration).
- [`Tests/Aria2CoreTests`](Tests/Aria2CoreTests) — Swift Testing unit test suite covering URL normalization, HTTPS + special-character passphrases, proxy auth headers, WSS→HTTPS fallback, bitfield decoding, magnet metadata visibility, path mapping, local file cleanup, and secret isolation.

---

## Contributing & License

Issues, pull requests, and translations are welcome!

Aria2Flow is free and open-source software licensed under the [**GNU General Public License v3.0**](LICENSE).
