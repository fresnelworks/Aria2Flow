import Foundation

public enum ByteFormatting {
    public static func bytes(_ count: Int64) -> String {
        let value = Double(max(0, count))
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var scaled = value
        var unitIdx = 0
        while scaled >= 1024.0 && unitIdx < units.count - 1 {
            scaled /= 1024.0
            unitIdx += 1
        }
        if unitIdx == 0 {
            return "\(Int64(scaled)) B"
        }
        if scaled >= 100 {
            return String(format: "%.0f %@", scaled, units[unitIdx])
        } else if scaled >= 10 {
            return String(format: "%.1f %@", scaled, units[unitIdx])
        } else {
            return String(format: "%.2f %@", scaled, units[unitIdx])
        }
    }

    public static func speed(_ bytesPerSecond: Int64) -> String {
        if bytesPerSecond <= 0 {
            return "0 B/s"
        }
        return "\(bytes(bytesPerSecond))/s"
    }

    public static func compactSpeed(_ bytesPerSecond: Int64) -> String {
        if bytesPerSecond <= 0 {
            return "0 B/s"
        }
        let value = Double(bytesPerSecond)
        let units = ["B", "K", "M", "G", "T"]
        var scaled = value
        var idx = 0
        while scaled >= 1024.0 && idx < units.count - 1 {
            scaled /= 1024.0
            idx += 1
        }
        if idx == 0 {
            return "\(Int64(scaled))B/s"
        }
        return scaled >= 10 ? String(format: "%.0f%@/s", scaled, units[idx]) : String(format: "%.1f%@/s", scaled, units[idx])
    }

    public static func eta(_ seconds: Int64?) -> String {
        guard let seconds, seconds >= 0 else { return "—" }
        if seconds < 60 {
            return "\(seconds)s"
        }
        let mins = seconds / 60
        let secs = seconds % 60
        if mins < 60 {
            return "\(mins)m \(secs)s"
        }
        let hours = mins / 60
        let remMins = mins % 60
        if hours < 24 {
            return "\(hours)h \(remMins)m"
        }
        let days = hours / 24
        let remHours = hours % 24
        return "\(days)d \(remHours)h"
    }

    /// Decodes aria2's hex-encoded piece bitfield into per-piece completion flags (MSB first).
    public static func decodeBitfield(_ hex: String, totalPieces: Int) -> [Bool] {
        guard !hex.isEmpty else { return [] }
        var bits: [Bool] = []
        bits.reserveCapacity(totalPieces > 0 ? totalPieces : hex.count * 4)

        for char in hex {
            guard let nibble = Int(String(char), radix: 16) else { continue }
            bits.append((nibble & 0x8) != 0)
            bits.append((nibble & 0x4) != 0)
            bits.append((nibble & 0x2) != 0)
            bits.append((nibble & 0x1) != 0)
        }

        if totalPieces > 0 && bits.count > totalPieces {
            return Array(bits.prefix(totalPieces))
        }
        return bits
    }

    /// Downsamples a potentially huge piece bitfield into `bucketCount` fill ratios in 0.0...1.0 for crisp Canvas rendering.
    public static func bitfieldBuckets(_ hex: String, totalPieces: Int, bucketCount: Int = 96) -> [Double] {
        let bits = decodeBitfield(hex, totalPieces: totalPieces)
        guard !bits.isEmpty, bucketCount > 0 else { return [] }
        if bits.count <= bucketCount {
            return bits.map { $0 ? 1.0 : 0.0 }
        }
        var buckets: [Double] = []
        buckets.reserveCapacity(bucketCount)
        let step = Double(bits.count) / Double(bucketCount)
        for i in 0..<bucketCount {
            let start = Int(Double(i) * step)
            let end = min(bits.count, max(start + 1, Int(Double(i + 1) * step)))
            var completed = 0
            for idx in start..<end where bits[idx] {
                completed += 1
            }
            buckets.append(Double(completed) / Double(end - start))
        }
        return buckets
    }

    /// Maps a remote server file path to a local macOS path when `localMountPath` is configured (or when local).
    public static func mapToLocalURL(
        remoteFilePath: String,
        remoteBaseDir: String,
        localMountPath: String,
        isLoopback: Bool
    ) -> URL? {
        let cleanFile = remoteFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanFile.isEmpty else { return nil }

        let cleanMount = localMountPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanMount.isEmpty {
            let base = remoteBaseDir.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let normFile = cleanFile.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let relative: String
            if !base.isEmpty && normFile.hasPrefix(base + "/") {
                relative = String(normFile.dropFirst(base.count + 1))
            } else {
                relative = (cleanFile as NSString).lastPathComponent
            }
            return URL(fileURLWithPath: cleanMount).appendingPathComponent(relative)
        }

        if isLoopback {
            return URL(fileURLWithPath: cleanFile)
        }
        return nil
    }
}
