<div align="center">
  <img src="docs/assets/logo.png" alt="Aria2Flow macOS 应用图标" width="96" height="96" />

  <h1>Aria2Flow</h1>

  <p>
    <strong>现代化的原生 macOS SwiftUI <code>aria2</code> 下载客户端</strong><br />
    基于 Swift 6 构建，原生完美支持 <strong>HTTPS / WSS 远程服务器与复杂密钥（Passphrase）</strong>，提供极简 / 完整双模式与轻量菜单栏驻留体验。
  </p>

  <p>
    <a href="README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong>
  </p>

  <p>
    <a href="https://github.com/fresnelworks/Aria2Flow/releases/latest">
      <img src="https://img.shields.io/github/v/release/fresnelworks/Aria2Flow?color=155EEF" alt="最新版本" />
    </a>
    <a href="https://github.com/fresnelworks/Aria2Flow/actions/workflows/ci.yml">
      <img src="https://github.com/fresnelworks/Aria2Flow/actions/workflows/ci.yml/badge.svg" alt="CI 状态" />
    </a>
    <img src="https://img.shields.io/badge/macOS-14%2B-155EEF?logo=apple&logoColor=white" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/架构-Apple%20Silicon%20%2B%20Intel-155EEF" alt="通用二进制 (arm64 + x86_64)" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6" />
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/许可证-GPL--3.0-blue.svg" alt="GPL-3.0 许可证" />
    </a>
  </p>
</div>

---

<p align="center">
  <img src="docs/screenshots/full-mode.png" alt="Aria2Flow 完整模式界面：半透明侧边栏、实时速率曲线与下载任务列表" width="100%" />
</p>

## 为什么选择 Aria2Flow？

许多传统的 macOS `aria2` 客户端在连接**反向代理 HTTPS 远程服务器**（如 nginx、Caddy、Traefik、Cloudflare Tunnel、群晖 / Unraid / 飞牛 NAS）时常常连接失败——例如不支持省略端口的 `https://aria2.example.com/jsonrpc`、无法正确处理含特殊字符的 `--rpc-secret` 密钥，或在反代屏蔽 WebSocket 时直接报错。

**Aria2Flow** 从设计之初就为**远程 HTTPS/WSS 与本地 `aria2c`** 打造，兼顾专业稳定性与克制优雅的原生 macOS 交互体验。

| 功能特性 | **Aria2Flow** | Aria2D | Web 界面 (AriaNg) |
| :--- | :---: | :---: | :---: |
| 省略端口的 HTTPS / WSS 地址（`https://aria2.example.com/jsonrpc`） | **支持** | 不支持（强制要求端口） | 支持 |
| 含特殊字符的复杂 `--rpc-secret` 密钥（通过 JSON-RPC `params` 传递） | **支持** | 部分支持（拼接在 URL 中） | 支持 |
| **自动传输（WSS → HTTPS）**，反代不支持 WebSocket 时无感回退 | **支持** | 不支持（仅 WS/WSS） | 需手动切换 |
| 独立的反代认证（HTTP Basic / Bearer / 自定义请求头） | **支持** | 不支持 | 仅依赖浏览器 |
| 单服务器 TLS 策略（系统信任 / 证书 SHA-256 锁定 / 局域网自签名） | **支持** | 有限支持 | 仅依赖浏览器 |
| 原生 macOS **极简模式** + **完整模式**双视图 | **支持** | 单一窗口 | 浏览器标签页 |
| 关闭主窗口后隐藏程序坞图标，**仅保留菜单栏后台运行** | **支持** | 部分支持 | 不支持 |
| 内置本地 `aria2c` 托管 + 远程 NAS SMB 路径映射 | **支持** | 仅本地 | 不支持 |
| 原生 Swift 6 / SwiftUI 通用二进制（Apple Silicon & Intel） | **支持** | 旧版 ObjC/Swift | Web |
| 完整中文 / 英文双语界面 | **支持** | 支持 | 支持 |

---

## 界面预览

<table>
  <tr>
    <td width="46%" align="center" valign="top">
      <img src="docs/screenshots/minimal-mode.png" alt="Aria2Flow 极简模式悬浮窗口：快速粘贴链接、拖拽种子与实时活动下载" width="100%" /><br />
      <strong>极简模式（默认）</strong><br />
      <sub>小巧紧凑的悬浮窗口，专注快速新建任务、拖放种子与当前活动下载。</sub>
    </td>
    <td width="54%" align="center" valign="top">
      <img src="docs/screenshots/add-server.png" alt="Aria2Flow 自动识别服务器弹窗，支持 HTTPS、WSS 和 RPC 密钥" width="100%" /><br />
      <strong>智能自动识别 HTTPS / WSS 服务器</strong><br />
      <sub>直接粘贴任意地址（甚至包含 <code>token:…@</code>），自动解析协议、地址与密钥。</sub>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <img src="docs/screenshots/settings-downloads.png" alt="Aria2Flow 人性化下载选项设置界面" width="72%" /><br />
      <strong>更人性化的 aria2 下载设置</strong><br />
      <sub><strong>常用</strong>模式提供直观的目录、MB/s 限速开关、并发连接数与一键拉取公开 BitTorrent Tracker；<strong>高级</strong>模式支持搜索全部参数。</sub>
    </td>
  </tr>
</table>

---

## 核心亮点

### 为远程 HTTPS / WSS 而生的网络与安全架构
- **零第三方网络库依赖：** 完全基于 Apple 原生 `URLSession` 与 `URLSessionWebSocketTask` 实现。
- **自动（WSS ↔ HTTPS）传输引擎：** 优先使用 WebSocket 实时推送事件；当反代未开启 WebSocket 升级时，自动无感降级为 HTTPS JSON-RPC，绝不重放存在歧义的写入型 RPC，并在瞬时断开后通过只读探测自动恢复 WebSocket。
- **安全传递复杂密钥与重定向防护：** `--rpc-secret` 严格放在 JSON-RPC `params` 中（`token:<secret>`），绝不暴露在 URL 内，完美支持 `@`、`/`、`:`、`%`、`#` 与空格等任意字符；拦截 RPC 接口的跨站/降级 HTTP 重定向，且 TLS 校验失败时绝不回退至明文 HTTP。
- **反代认证与自定义请求头：** 支持独立配置 HTTP Basic、Bearer Token 或自定义 Header（如 Cloudflare Access 的 `CF-Access-Client-Id` / `CF-Access-Client-Secret`）。
- **细粒度 TLS 证书策略：** 按服务器分别配置系统默认信任、叶子证书 SHA-256 指纹锁定，或局域网自签名证书放行。
- **开源版零钥匙串弹窗（混合凭据存储）：** 证书签名版本自动使用 macOS 钥匙串；社区免费开源版（Ad-hoc 签名）自动使用原子创建的 `0600` 独立凭据文件（`credentials.json`，与 `servers.json` 彻底隔离），更新升级不再反复弹窗要求输入密码。

### 克制精致的原生 macOS 体验
- **极简 / 完整双模式（`⌘\` 一键切换）：**
  - **极简模式（默认）：** 仅保留快速输入栏、拖放区和当前活动下载，轻量不打扰。
  - **完整模式：** 半透明单色侧边栏与多服务器并发连接（0ms 瞬切并实时显示状态）、实时下载/上传速率曲线、基于 `NSTableView` 虚拟化渲染的多选任务列表（支持 `⌘-点击`、`⇧-点击`、`⇧⌘A`），以及可折叠右侧检查器（`⌥⌘I`），支持分段位图（Bitfield）、种子文件夹树形勾选、镜像链接编辑、Peer/Tracker 查看与单任务参数修改。
  - 两种模式**各自独立记忆上次调整的窗口大小**。
- **菜单栏后台驻留与程序坞速率：** 默认开启——关闭主窗口（`⌘W`）后自动隐藏程序坞（Dock）图标，仅保留菜单栏图标显示实时汇总网速与活动任务数、快速新建下载与一键暂停/继续；可在 **设置 → 通用** 中配置登录时自动启动、启动时隐藏主窗口及程序坞图标实时速率。
- **一键清理失败任务：** 支持一键清空全部失败/已移除记录，并可勾选**同时删除本地残留文件与 `.aria2` 控制文件**（优先移至废纸篓，拒绝目录与越界符号链接）。
- **远程 NAS 路径映射：** 将远程下载目录（支持远程根目录 `/` 或子目录如 `/mnt/media/downloads`）映射为本地已挂载的 SMB/NFS 路径（`/Volumes/Media/downloads`），远程任务也能直接**在访达中显示**与安全清理。
- **活动与 RPC 日志（`⌥⌘L`）：** 应用内直接查看自动脱敏的 RPC 活动记录、本地 `aria2c.log` 与 `aria2.conf`。
- **中英文双语原生支持：** 内置完整的**简体中文**与 **English** 界面，一键切换。

### 本地 `aria2c` 托管与自动更新
- **可选本地守护进程：** 自动检测 Homebrew 安装的 `aria2c`（`/opt/homebrew/bin/aria2c` 或 `/usr/local/bin/aria2c`）或自定义路径，支持断点会话持久化与一键启停。
- **自动更新与 Homebrew Tap：** 集成 **Sparkle 2** 自动更新框架，并已发布官方 Homebrew Tap（[`fresnelworks/homebrew-tap`](https://github.com/fresnelworks/homebrew-tap)，Cask 定义同步保存于 [`Packaging/Homebrew/aria2flow.rb`](Packaging/Homebrew/aria2flow.rb)）。

---

## 安装方式

### 方式一：Homebrew Cask（推荐）
```bash
brew tap fresnelworks/tap
brew install --cask aria2flow
```

或一条命令直接安装：
```bash
brew install --cask fresnelworks/tap/aria2flow
```

后续更新：
```bash
brew upgrade --cask aria2flow
```

### 方式二：下载安装包（通用版，支持 Apple Silicon 与 Intel Mac）
前往 [**fresnelworks.com/aria2flow**](https://fresnelworks.com/aria2flow) 或 [**GitHub Releases**](https://github.com/fresnelworks/Aria2Flow/releases/latest) 下载最新的通用二进制 `.dmg`，打开后将 **Aria2Flow.app** 拖入「应用程序」文件夹即可使用。

> **开源未公证版本首次打开提示：** 首次启动可右键点击 **Aria2Flow.app** → **打开**，或在终端执行：
> `xattr -dr com.apple.quarantine /Applications/Aria2Flow.app`

### 方式三：从源码构建
环境要求：**macOS 14+** 与 **Xcode / Swift 6**。

```bash
git clone https://github.com/fresnelworks/Aria2Flow.git
cd Aria2Flow

# 运行单元测试（Swift Testing）
swift test

# 构建当前架构的 Aria2Flow.app
./scripts/build-app.sh

# 或构建通用二进制版本（同时支持 Apple Silicon arm64 与 Intel x86_64）
UNIVERSAL=1 ./scripts/build-app.sh

# 启动应用
open dist/Aria2Flow.app
```

---

## 连接远程 HTTPS / WSS aria2 服务器

1. 按 **`⇧⌘N`**（或点击侧边栏「服务器」右侧的 **`+`**）打开**添加服务器**。
2. 在默认的**自动识别**模式下直接粘贴你的 RPC 地址，支持以下任意格式：
   - `https://aria2.example.com/jsonrpc`
   - `wss://aria2.example.com/jsonrpc`
   - `https://token:你的密钥@aria2.example.com/jsonrpc` *（自动提取密钥并从 URL 中剥离）*
   - `http://192.168.1.50:6800` *（带密钥的局域网明文 HTTP 服务请显式填写 `http://`；无协议头的远程凭据地址默认仅通过 HTTPS 连接）*
3. 如未内联粘贴，填入 **RPC 密钥 / 通行短语**，点击**检测并保存**即可。
4. 如需配置 Cloudflare Access、HTTP Basic 认证、TLS 证书锁定或 NAS SMB 路径映射，点击右上角切换到**手动**模式。

---

## 常用快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘N` | 新建下载（URL、磁力链、`.torrent`、`.metalink`） |
| `⇧⌘N` | 添加服务器 |
| `⌘\` | 切换极简模式 / 完整模式 |
| `⌥⌘I` | 显示 / 隐藏右侧检查器 |
| `⌥⌘L` | 活动与 RPC 日志 |
| `⌘P` | 暂停 / 继续选中任务 |
| `⌘⌫` | 移除选中任务 |
| `⇧⌘A` | 全选当前列表任务 |
| `⌘R` | 立即刷新 |
| `⌘0` | 显示主窗口 |
| `⌘,` | 打开设置 |
| `⌘W` | 关闭主窗口（默认隐藏程序坞图标并保留菜单栏运行） |

---

## 项目架构

- [`Sources/Aria2Core`](Sources/Aria2Core) — 纯 Swift 6 核心库，零 UI 依赖（`Aria2Client`、`AutoAria2Transport`、`HTTPJSONRPCTransport`、`WebSocketJSONRPCTransport`、`RPCURLBuilder`、`TLSSessionDelegate`、`HybridSecretStore`、`LocalAria2Manager`、`LocalFileCleaner`、`FileTreeBuilder`、`RPCActivityLogger`、`TaskTimestampTracker`、`TrackerListFetcher`）。
- [`Sources/Aria2Flow`](Sources/Aria2Flow) — 原生 macOS SwiftUI 应用层（`AppStore`、`MinimalView`、`ContentView`、`DownloadListView`、`InspectorView`、`ServerEditorSheet`、`SettingsView`、`MenuBarView`、`ActivityLogSheet`、`WindowModeConfigurator`、`DropPayloadLoader` 与 Sparkle 2 集成）。
- [`Tests/Aria2CoreTests`](Tests/Aria2CoreTests) — 7 个测试套件共 35 项 Swift Testing 单元测试，覆盖 URL 规范化、HTTPS 与特殊字符密钥、反代认证头、HTTP 重定向拦截、TLS 证书指纹校验计数、WSS↔HTTPS 自动降级与写入防重放、请求取消、Bitfield 解析、种子文件树分组、磁力链元数据可见性、NAS 路径映射与描述符安全清理、以及凭据隔离与事务回滚。

---

## 参与贡献与开源协议

欢迎提交 Issue、Pull Request 或改进多语言翻译！

Aria2Flow 是自由开源软件，采用 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE) 协议开源。

---

**由 [FresnelWorks](https://fresnelworks.com/?ref=aria2flow) 打造** — 专注本地优先的原生桌面工具。  
同工作室出品：[MuxBench](https://fresnelworks.com/muxbench/?ref=aria2flow)（原生硬件遥测工作台） · [VeilDesk](https://fresnelworks.com/veildesk/?ref=aria2flow)（零联网可逆文档脱敏工作台）。
