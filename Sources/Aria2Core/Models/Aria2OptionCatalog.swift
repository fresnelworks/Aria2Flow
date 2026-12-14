import Foundation

public enum Aria2OptionCategory: String, CaseIterable, Sendable, Hashable {
    case general = "General"
    case speedAndConnections = "Speed & Connections"
    case httpAndProxy = "HTTP & Proxy"
    case bittorrent = "BitTorrent"
    case filesAndStorage = "Files & Storage"
}

public enum Aria2OptionValueKind: Sendable, Hashable {
    case text
    case integer
    case boolean
    case size
    case choice([String])
}

public struct Aria2OptionDefinition: Sendable, Hashable, Identifiable {
    public var id: String { key }
    public let key: String
    public let titleEN: String
    public let titleZH: String
    public let category: Aria2OptionCategory
    public let valueKind: Aria2OptionValueKind
    public let summaryEN: String
    public let summaryZH: String
    public let isCommon: Bool
    public let supportsGlobalChange: Bool
    public let supportsTaskChange: Bool

    public init(
        key: String,
        titleEN: String,
        titleZH: String,
        category: Aria2OptionCategory,
        valueKind: Aria2OptionValueKind,
        summaryEN: String,
        summaryZH: String,
        isCommon: Bool = false,
        supportsGlobalChange: Bool = true,
        supportsTaskChange: Bool = true
    ) {
        self.key = key
        self.titleEN = titleEN
        self.titleZH = titleZH
        self.category = category
        self.valueKind = valueKind
        self.summaryEN = summaryEN
        self.summaryZH = summaryZH
        self.isCommon = isCommon
        self.supportsGlobalChange = supportsGlobalChange
        self.supportsTaskChange = supportsTaskChange
    }
}

public enum Aria2OptionCatalog {
    public static let all: [Aria2OptionDefinition] = [
        // General / Common
        .init(
            key: "dir",
            titleEN: "Download Directory",
            titleZH: "默认下载目录",
            category: .general,
            valueKind: .text,
            summaryEN: "Directory to store downloaded files on the aria2 server.",
            summaryZH: "aria2 服务器保存下载文件的目录。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "max-concurrent-downloads",
            titleEN: "Max Concurrent Downloads",
            titleZH: "最大同时下载数",
            category: .speedAndConnections,
            valueKind: .integer,
            summaryEN: "Maximum number of parallel downloads.",
            summaryZH: "同时进行的最大任务数。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "max-overall-download-limit",
            titleEN: "Global Download Limit",
            titleZH: "全局下载限速",
            category: .speedAndConnections,
            valueKind: .size,
            summaryEN: "Overall max download speed (e.g. 0 for unlimited, 10M, 500K).",
            summaryZH: "全局最大下载速度（0 为不限速，如 10M、500K）。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "max-overall-upload-limit",
            titleEN: "Global Upload Limit",
            titleZH: "全局上传限速",
            category: .speedAndConnections,
            valueKind: .size,
            summaryEN: "Overall max upload speed (0 for unlimited).",
            summaryZH: "全局最大上传速度（0 为不限速）。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "max-download-limit",
            titleEN: "Per-Task Download Limit",
            titleZH: "单任务下载限速",
            category: .speedAndConnections,
            valueKind: .size,
            summaryEN: "Max download speed per task (0 for unlimited).",
            summaryZH: "单个任务的最大下载速度（0 为不限速）。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: true
        ),
        .init(
            key: "max-upload-limit",
            titleEN: "Per-Task Upload Limit",
            titleZH: "单任务上传限速",
            category: .speedAndConnections,
            valueKind: .size,
            summaryEN: "Max upload speed per task (0 for unlimited).",
            summaryZH: "单个任务的最大上传速度（0 为不限速）。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: true
        ),
        .init(
            key: "split",
            titleEN: "Split Connections",
            titleZH: "单任务分片数",
            category: .speedAndConnections,
            valueKind: .integer,
            summaryEN: "Download a file using N connections.",
            summaryZH: "单个文件拆分使用的连接数。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "max-connection-per-server",
            titleEN: "Max Connections Per Server",
            titleZH: "单服务器最大连接数",
            category: .speedAndConnections,
            valueKind: .integer,
            summaryEN: "Maximum number of connections to one server for each download (1–16).",
            summaryZH: "每个下载任务对同一服务器的最大连接数（1–16）。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "min-split-size",
            titleEN: "Min Split Size",
            titleZH: "最小分片大小",
            category: .speedAndConnections,
            valueKind: .size,
            summaryEN: "Minimum piece size to split HTTP/FTP downloads (e.g. 10M, 20M).",
            summaryZH: "HTTP/FTP 下载允许分片的最小体积（如 10M、20M）。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "continue",
            titleEN: "Continue Partial Downloads",
            titleZH: "断点续传",
            category: .filesAndStorage,
            valueKind: .boolean,
            summaryEN: "Resume getting a partially-downloaded file.",
            summaryZH: "继续下载未完成的文件。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "allow-overwrite",
            titleEN: "Allow Overwrite",
            titleZH: "允许覆盖已有文件",
            category: .filesAndStorage,
            valueKind: .boolean,
            summaryEN: "Restart download from scratch if corresponding control file doesn't exist.",
            summaryZH: "若无控制文件，允许覆盖同名文件重新下载。",
            isCommon: false
        ),
        .init(
            key: "auto-file-renaming",
            titleEN: "Auto File Renaming",
            titleZH: "自动重命名冲突文件",
            category: .filesAndStorage,
            valueKind: .boolean,
            summaryEN: "Rename file if the same file already exists.",
            summaryZH: "同名文件存在时自动重命名。",
            isCommon: false
        ),
        .init(
            key: "file-allocation",
            titleEN: "File Allocation",
            titleZH: "文件预分配方式",
            category: .filesAndStorage,
            valueKind: .choice(["none", "prealloc", "trunc", "falloc"]),
            summaryEN: "Disk pre-allocation method before downloading.",
            summaryZH: "下载前的磁盘空间分配策略。",
            isCommon: false,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "lowest-speed-limit",
            titleEN: "Lowest Speed Limit",
            titleZH: "最低速度阈值",
            category: .speedAndConnections,
            valueKind: .size,
            summaryEN: "Close connection if download speed stays below this value.",
            summaryZH: "若速度低于此值则断开连接。",
            isCommon: false
        ),
        .init(
            key: "max-tries",
            titleEN: "Max Retries",
            titleZH: "最大重试次数",
            category: .httpAndProxy,
            valueKind: .integer,
            summaryEN: "Number of retry attempts (0 = unlimited).",
            summaryZH: "失败重试次数（0 为无限重试）。",
            isCommon: false
        ),
        .init(
            key: "retry-wait",
            titleEN: "Retry Wait (Seconds)",
            titleZH: "重试间隔（秒）",
            category: .httpAndProxy,
            valueKind: .integer,
            summaryEN: "Seconds to wait between retries.",
            summaryZH: "两次重试之间等待的秒数。",
            isCommon: false
        ),
        .init(
            key: "timeout",
            titleEN: "Connection Timeout (Seconds)",
            titleZH: "连接超时（秒）",
            category: .httpAndProxy,
            valueKind: .integer,
            summaryEN: "Timeout in seconds for download connections.",
            summaryZH: "下载连接的超时时间（秒）。",
            isCommon: false
        ),
        .init(
            key: "all-proxy",
            titleEN: "Proxy URL (All Protocols)",
            titleZH: "全局代理地址",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "HTTP/HTTPS proxy used for downloads (e.g. http://127.0.0.1:7890).",
            summaryZH: "aria2 下载任务使用的代理（如 http://127.0.0.1:7890）。",
            isCommon: true
        ),
        .init(
            key: "no-proxy",
            titleEN: "Proxy Bypass Hosts",
            titleZH: "代理排除列表",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Comma-separated hostnames or domains that bypass proxy.",
            summaryZH: "不走代理的域名或主机（逗号分隔）。",
            isCommon: false
        ),
        .init(
            key: "user-agent",
            titleEN: "User-Agent",
            titleZH: "User-Agent",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Custom HTTP User-Agent string for download requests.",
            summaryZH: "下载请求使用的自定义 User-Agent。",
            isCommon: false
        ),
        .init(
            key: "referer",
            titleEN: "Referer",
            titleZH: "Referer",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "HTTP Referer header sent with downloads.",
            summaryZH: "下载请求附带的 HTTP Referer 头。",
            isCommon: false
        ),
        .init(
            key: "bt-max-peers",
            titleEN: "BT Max Peers",
            titleZH: "BT 最大连接节点数",
            category: .bittorrent,
            valueKind: .integer,
            summaryEN: "Maximum number of peers per torrent (0 = unlimited).",
            summaryZH: "单个种子最大连接节点数（0 为不限）。",
            isCommon: false
        ),
        .init(
            key: "bt-request-peer-speed-limit",
            titleEN: "BT Peer Speed Target",
            titleZH: "BT 节点提速阈值",
            category: .bittorrent,
            valueKind: .size,
            summaryEN: "Increase peer count if torrent download speed is below this threshold.",
            summaryZH: "速度低于此值时尝试连接更多节点。",
            isCommon: false
        ),
        .init(
            key: "bt-tracker",
            titleEN: "BT Extra Trackers",
            titleZH: "BT 附加 Tracker 列表",
            category: .bittorrent,
            valueKind: .text,
            summaryEN: "Comma-separated list of additional BitTorrent tracker URLs.",
            summaryZH: "逗号分隔的附加 BitTorrent Tracker 列表。",
            isCommon: true,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "seed-ratio",
            titleEN: "Seed Ratio",
            titleZH: "做种分享率",
            category: .bittorrent,
            valueKind: .text,
            summaryEN: "Stop seeding once upload/download ratio reaches this value (e.g. 1.0).",
            summaryZH: "达到指定上传/下载比率后停止做种（如 1.0）。",
            isCommon: false,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "seed-time",
            titleEN: "Seed Time (Minutes)",
            titleZH: "做种时间（分钟）",
            category: .bittorrent,
            valueKind: .integer,
            summaryEN: "Minutes to seed after completion (0 disables seeding).",
            summaryZH: "下载完成后继续做种的分钟数（0 为不做种）。",
            isCommon: false,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "follow-torrent",
            titleEN: "Follow .torrent Files",
            titleZH: "自动解析种子文件",
            category: .bittorrent,
            valueKind: .choice(["true", "false", "mem"]),
            summaryEN: "Automatically start downloading when a .torrent file finishes downloading.",
            summaryZH: "下载 .torrent 后是否自动开始 BT 下载。",
            isCommon: false
        ),
        .init(
            key: "bt-save-metadata",
            titleEN: "Save BT Metadata",
            titleZH: "保存磁力链接元数据",
            category: .bittorrent,
            valueKind: .boolean,
            summaryEN: "Save magnet metadata as a .torrent file.",
            summaryZH: "将磁力链接元数据保存为 .torrent 文件。",
            isCommon: false
        ),
        .init(
            key: "optimize-concurrent-downloads",
            titleEN: "Optimize Concurrent Downloads",
            titleZH: "自适应并发任务数",
            category: .speedAndConnections,
            valueKind: .boolean,
            summaryEN: "Automatically adjust concurrent downloads based on measured bandwidth.",
            summaryZH: "根据当前带宽自动优化同时下载的任务数。",
            isCommon: false,
            supportsGlobalChange: true,
            supportsTaskChange: false
        ),
        .init(
            key: "connect-timeout",
            titleEN: "Connect Timeout (s)",
            titleZH: "连接建立超时（秒）",
            category: .httpAndProxy,
            valueKind: .integer,
            summaryEN: "Seconds to wait when establishing an HTTP/FTP/proxy connection.",
            summaryZH: "建立 HTTP/FTP/代理连接时的超时时间（秒）。",
            isCommon: false
        ),
        .init(
            key: "header",
            titleEN: "Custom HTTP Header",
            titleZH: "自定义 HTTP 请求头",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Extra HTTP header (e.g. Cookie: session=abc).",
            summaryZH: "附加 HTTP 请求头（如 Cookie: session=abc）。",
            isCommon: false
        ),
        .init(
            key: "http-user",
            titleEN: "HTTP Username",
            titleZH: "HTTP 认证用户名",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Username for HTTP authentication.",
            summaryZH: "HTTP 基本认证用户名。",
            isCommon: false
        ),
        .init(
            key: "http-passwd",
            titleEN: "HTTP Password",
            titleZH: "HTTP 认证密码",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Password for HTTP authentication.",
            summaryZH: "HTTP 基本认证密码。",
            isCommon: false
        ),
        .init(
            key: "ftp-user",
            titleEN: "FTP Username",
            titleZH: "FTP 用户名",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Username for FTP downloads.",
            summaryZH: "FTP 下载认证用户名。",
            isCommon: false
        ),
        .init(
            key: "ftp-passwd",
            titleEN: "FTP Password",
            titleZH: "FTP 密码",
            category: .httpAndProxy,
            valueKind: .text,
            summaryEN: "Password for FTP downloads.",
            summaryZH: "FTP 下载认证密码。",
            isCommon: false
        ),
        .init(
            key: "check-integrity",
            titleEN: "Check File Integrity",
            titleZH: "校验文件完整性",
            category: .filesAndStorage,
            valueKind: .boolean,
            summaryEN: "Verify piece hashes or checksums for BitTorrent and Metalink downloads.",
            summaryZH: "校验 BitTorrent / Metalink 文件的分片哈希值。",
            isCommon: false
        ),
        .init(
            key: "remote-time",
            titleEN: "Preserve Remote Timestamp",
            titleZH: "保留远程文件修改时间",
            category: .filesAndStorage,
            valueKind: .boolean,
            summaryEN: "Apply the server's Last-Modified timestamp to downloaded files.",
            summaryZH: "将服务器返回的文件修改时间应用到本地文件。",
            isCommon: false
        ),
        .init(
            key: "realtime-chunk-checksum",
            titleEN: "Realtime Chunk Checksum",
            titleZH: "实时分片校验",
            category: .filesAndStorage,
            valueKind: .boolean,
            summaryEN: "Validate chunks as they download when checksums are available.",
            summaryZH: "在存在校验和时边下载边校验每个分片。",
            isCommon: false
        ),
        .init(
            key: "bt-require-crypto",
            titleEN: "Require BT Encryption",
            titleZH: "强制加密 BT 连接",
            category: .bittorrent,
            valueKind: .boolean,
            summaryEN: "Reject legacy unencrypted BitTorrent handshakes.",
            summaryZH: "拒绝未加密的旧版 BitTorrent 握手连接。",
            isCommon: false
        ),
        .init(
            key: "bt-force-encryption",
            titleEN: "Force Full BT Encryption",
            titleZH: "强制全程加密 BT 流量",
            category: .bittorrent,
            valueKind: .boolean,
            summaryEN: "Require full payload encryption with BitTorrent peers.",
            summaryZH: "要求与 BT 节点的所有数据传输均使用加密。",
            isCommon: false
        ),
        .init(
            key: "bt-enable-lpd",
            titleEN: "Enable Local Peer Discovery",
            titleZH: "启用本地节点发现 (LPD)",
            category: .bittorrent,
            valueKind: .boolean,
            summaryEN: "Discover BitTorrent peers on the local network.",
            summaryZH: "在局域网内自动发现 BitTorrent 节点。",
            isCommon: false
        ),
        .init(
            key: "enable-peer-exchange",
            titleEN: "Enable Peer Exchange (PEX)",
            titleZH: "启用节点交换 (PEX)",
            category: .bittorrent,
            valueKind: .boolean,
            summaryEN: "Exchange peer lists with connected BitTorrent peers.",
            summaryZH: "与已连接的 BT 节点互相交换可用节点列表。",
            isCommon: false
        ),
        .init(
            key: "bt-remove-unselected-file",
            titleEN: "Remove Unselected BT Files",
            titleZH: "完成后删除未勾选文件",
            category: .bittorrent,
            valueKind: .boolean,
            summaryEN: "Delete unselected torrent files once the download finishes.",
            summaryZH: "BT 任务完成后自动清理未勾选的关联文件。",
            isCommon: false
        ),
        .init(
            key: "bt-stop-timeout",
            titleEN: "BT Stop Timeout (s)",
            titleZH: "BT 无速度超时（秒）",
            category: .bittorrent,
            valueKind: .integer,
            summaryEN: "Stop BitTorrent download if speed stays 0 for this many seconds (0 disables).",
            summaryZH: "BT 下载速度持续为 0 超过此秒数时自动停止（0 为不限）。",
            isCommon: false
        ),
        .init(
            key: "follow-metalink",
            titleEN: "Follow Metalink Files",
            titleZH: "自动解析 Metalink 文件",
            category: .filesAndStorage,
            valueKind: .choice(["true", "false", "mem"]),
            summaryEN: "Automatically start downloading when a .metalink file finishes.",
            summaryZH: "下载 .metalink 文件后自动开始解析下载。",
            isCommon: false
        ),
    ]

    public static var common: [Aria2OptionDefinition] {
        all.filter(\.isCommon)
    }

    public static func definition(for key: String) -> Aria2OptionDefinition? {
        all.first { $0.key == key }
    }

    /// Parses newline-delimited `key=value` custom aria2 options (ignoring blank lines and `#` comments).
    public static func parseCustomOptions(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                result[key] = value
            }
        }
        return result
    }
}
