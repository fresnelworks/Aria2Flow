import Foundation

public enum DownloadStatus: String, Codable, Sendable, Hashable, CaseIterable {
    case active
    case waiting
    case paused
    case complete
    case error
    case removed

    public var isRunningOrQueued: Bool {
        self == .active || self == .waiting || self == .paused
    }

    public var isStopped: Bool {
        self == .complete || self == .error || self == .removed
    }

    public var isFailed: Bool {
        self == .error || self == .removed
    }
}

public struct DownloadURI: Codable, Sendable, Hashable {
    public let uri: String
    public let status: String

    public init(uri: String, status: String = "") {
        self.uri = uri
        self.status = status
    }
}

public struct DownloadFile: Codable, Sendable, Hashable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let path: String
    public let length: Int64
    public let completedLength: Int64
    public let selected: Bool
    public let uris: [DownloadURI]

    public init(
        index: Int,
        path: String,
        length: Int64,
        completedLength: Int64,
        selected: Bool,
        uris: [DownloadURI] = []
    ) {
        self.index = index
        self.path = path
        self.length = length
        self.completedLength = completedLength
        self.selected = selected
        self.uris = uris
    }

    public var progress: Double {
        guard length > 0 else { return completedLength > 0 ? 1.0 : 0.0 }
        return min(1.0, max(0.0, Double(completedLength) / Double(length)))
    }

    public var fileName: String {
        if path.isEmpty {
            return uris.first?.uri ?? "File #\(index)"
        }
        return (path as NSString).lastPathComponent
    }
}

public struct BitTorrentInfo: Sendable, Hashable {
    public let name: String?
    public let comment: String?
    public let creationDate: Date?
    public let mode: String?
    public let announceList: [[String]]

    public init(
        name: String? = nil,
        comment: String? = nil,
        creationDate: Date? = nil,
        mode: String? = nil,
        announceList: [[String]] = []
    ) {
        self.name = name
        self.comment = comment
        self.creationDate = creationDate
        self.mode = mode
        self.announceList = announceList
    }
}

public struct PeerInfo: Sendable, Hashable, Identifiable {
    public var id: String { "\(ip):\(port)-\(peerId)" }
    public let peerId: String
    public let ip: String
    public let port: Int
    public let bitfield: String
    public let amChoking: Bool
    public let peerChoking: Bool
    public let downloadSpeed: Int64
    public let uploadSpeed: Int64
    public let seeder: Bool

    public init(
        peerId: String,
        ip: String,
        port: Int,
        bitfield: String,
        amChoking: Bool,
        peerChoking: Bool,
        downloadSpeed: Int64,
        uploadSpeed: Int64,
        seeder: Bool
    ) {
        self.peerId = peerId
        self.ip = ip
        self.port = port
        self.bitfield = bitfield
        self.amChoking = amChoking
        self.peerChoking = peerChoking
        self.downloadSpeed = downloadSpeed
        self.uploadSpeed = uploadSpeed
        self.seeder = seeder
    }
}

public struct DownloadTask: Sendable, Hashable, Identifiable {
    public var id: String { gid }
    public let gid: String
    public let status: DownloadStatus
    public let totalLength: Int64
    public let completedLength: Int64
    public let uploadLength: Int64
    public let downloadSpeed: Int64
    public let uploadSpeed: Int64
    public let connections: Int
    public let numSeeders: Int
    public let isSeeder: Bool
    public let dir: String
    public let bitfield: String
    public let numPieces: Int
    public let pieceLength: Int64
    public let errorCode: String?
    public let errorMessage: String?
    public let followedBy: [String]
    public let following: String?
    public let belongsTo: String?
    public let infoHash: String?
    public let files: [DownloadFile]
    public let bittorrent: BitTorrentInfo?
    /// Precomputed once at decode/init time so O(N log N) sorting, filtering, and row rendering
    /// never re-parse URLs or file paths.
    public let displayName: String

    public init(
        gid: String,
        status: DownloadStatus,
        totalLength: Int64 = 0,
        completedLength: Int64 = 0,
        uploadLength: Int64 = 0,
        downloadSpeed: Int64 = 0,
        uploadSpeed: Int64 = 0,
        connections: Int = 0,
        numSeeders: Int = 0,
        isSeeder: Bool = false,
        dir: String = "",
        bitfield: String = "",
        numPieces: Int = 0,
        pieceLength: Int64 = 0,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        followedBy: [String] = [],
        following: String? = nil,
        belongsTo: String? = nil,
        infoHash: String? = nil,
        files: [DownloadFile] = [],
        bittorrent: BitTorrentInfo? = nil
    ) {
        self.gid = gid
        self.status = status
        self.totalLength = totalLength
        self.completedLength = completedLength
        self.uploadLength = uploadLength
        self.downloadSpeed = downloadSpeed
        self.uploadSpeed = uploadSpeed
        self.connections = connections
        self.numSeeders = numSeeders
        self.isSeeder = isSeeder
        self.dir = dir
        self.bitfield = bitfield
        self.numPieces = numPieces
        self.pieceLength = pieceLength
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.followedBy = followedBy
        self.following = following
        self.belongsTo = belongsTo
        self.infoHash = infoHash
        self.files = files
        self.bittorrent = bittorrent
        self.displayName = Self.computeDisplayName(
            gid: gid,
            dir: dir,
            files: files,
            bittorrent: bittorrent
        )
    }

    public var isBitTorrent: Bool {
        bittorrent != nil || (infoHash != nil && !(infoHash ?? "").isEmpty)
    }

    public var isFetchingMetadata: Bool {
        status.isRunningOrQueued && (files.first?.path.hasPrefix("[METADATA]") ?? false)
    }

    /// True when a BitTorrent download has reached 100% and is actively seeding.
    public var isSeedingCompleted: Bool {
        status == .active
            && isBitTorrent
            && isSeeder
            && !isFetchingMetadata
            && totalLength > 0
            && completedLength >= totalLength
    }

    /// True only for completed/superseded magnet metadata stubs that have already been
    /// replaced by the real torrent download—never hides active, waiting, paused, or failed tasks.
    public var isMetadataOnly: Bool {
        guard status == .complete || status == .removed else {
            return false
        }
        if !followedBy.isEmpty {
            return true
        }
        if let firstPath = files.first?.path, firstPath.hasPrefix("[METADATA]") {
            return true
        }
        return false
    }

    public var primaryURI: String? {
        for file in files {
            if let uri = file.uris.first?.uri, !uri.isEmpty {
                return uri
            }
        }
        return nil
    }

    public var primaryPath: String? {
        for file in files {
            if !file.path.isEmpty {
                return file.path
            }
        }
        return nil
    }

    private static func computeDisplayName(
        gid: String,
        dir: String,
        files: [DownloadFile],
        bittorrent: BitTorrentInfo?
    ) -> String {
        if let btName = bittorrent?.name, !btName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return btName
        }
        if let path = files.first(where: { !$0.path.isEmpty })?.path {
            if path.hasPrefix("[METADATA]") {
                return String(path.dropFirst("[METADATA]".count))
            }
            let relative = Self.relativeDisplayPath(path: path, dir: dir)
            if !relative.isEmpty {
                return relative
            }
        }
        if let uri = files.first(where: { !($0.uris.first?.uri.isEmpty ?? true) })?.uris.first?.uri {
            if let extracted = Self.extractNameFromURI(uri), !extracted.isEmpty {
                return extracted
            }
            return uri
        }
        return gid
    }

    public var progress: Double {
        if totalLength > 0 {
            return min(1.0, max(0.0, Double(completedLength) / Double(totalLength)))
        }
        return status == .complete ? 1.0 : 0.0
    }

    public var etaSeconds: Int64? {
        guard status == .active, totalLength > completedLength, downloadSpeed > 0 else {
            return nil
        }
        return (totalLength - completedLength) / downloadSpeed
    }

    public var shareRatio: Double? {
        guard isBitTorrent, completedLength > 0 else { return nil }
        return Double(uploadLength) / Double(completedLength)
    }

    private static func relativeDisplayPath(path: String, dir: String) -> String {
        let trimmedDir = dir.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanPath = path
        if !trimmedDir.isEmpty {
            let prefix = "/" + trimmedDir + "/"
            if cleanPath.hasPrefix(prefix) {
                let rel = String(cleanPath.dropFirst(prefix.count))
                if !rel.isEmpty { return rel }
            }
        }
        return (cleanPath as NSString).lastPathComponent
    }

    public static func extractNameFromURI(_ raw: String) -> String? {
        if raw.lowercased().hasPrefix("magnet:?") {
            if let comps = URLComponents(string: raw),
               let dn = comps.queryItems?.first(where: { $0.name.lowercased() == "dn" })?.value,
               !dn.isEmpty {
                return dn.replacingOccurrences(of: "+", with: " ")
            }
        }
        guard let url = URL(string: raw) else {
            return nil
        }
        let last = url.lastPathComponent
        if !last.isEmpty && last != "/" {
            return last.removingPercentEncoding ?? last
        }
        return url.host
    }
}

public struct GlobalStat: Sendable, Equatable {
    public let downloadSpeed: Int64
    public let uploadSpeed: Int64
    public let numActive: Int
    public let numWaiting: Int
    public let numStopped: Int
    public let numStoppedTotal: Int

    public init(
        downloadSpeed: Int64 = 0,
        uploadSpeed: Int64 = 0,
        numActive: Int = 0,
        numWaiting: Int = 0,
        numStopped: Int = 0,
        numStoppedTotal: Int = 0
    ) {
        self.downloadSpeed = downloadSpeed
        self.uploadSpeed = uploadSpeed
        self.numActive = numActive
        self.numWaiting = numWaiting
        self.numStopped = numStopped
        self.numStoppedTotal = numStoppedTotal
    }
}

public struct Aria2Version: Sendable, Equatable {
    public let version: String
    public let enabledFeatures: [String]

    public init(version: String, enabledFeatures: [String] = []) {
        self.version = version
        self.enabledFeatures = enabledFeatures
    }
}

public struct Aria2Snapshot: Sendable, Equatable {
    public let tasks: [DownloadTask]
    public let globalStat: GlobalStat
    public let transport: ActiveTransportKind
    public let fetchedAt: Date

    public init(
        tasks: [DownloadTask],
        globalStat: GlobalStat,
        transport: ActiveTransportKind,
        fetchedAt: Date = Date()
    ) {
        self.tasks = tasks
        self.globalStat = globalStat
        self.transport = transport
        self.fetchedAt = fetchedAt
    }
}
