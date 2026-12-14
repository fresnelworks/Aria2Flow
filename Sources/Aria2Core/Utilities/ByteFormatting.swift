import Foundation

public enum ByteFormatting {
    private static let byteUnits = ["B", "KB", "MB", "GB", "TB", "PB"]
    private static let compactUnits = ["B", "K", "M", "G", "T"]

    public static func bytes(_ count: Int64) -> String {
        if count <= 0 { return "0 B" }
        if count < 1024 { return "\(count) B" }
        var scaled = Double(count)
        var unitIdx = 0
        while scaled >= 1024.0 && unitIdx < byteUnits.count - 1 {
            scaled /= 1024.0
            unitIdx += 1
        }
        if scaled >= 100 {
            return "\(Int64(scaled.rounded())) \(byteUnits[unitIdx])"
        } else if scaled >= 10 {
            return "\(formatOneDecimal(scaled)) \(byteUnits[unitIdx])"
        } else {
            return "\(formatTwoDecimals(scaled)) \(byteUnits[unitIdx])"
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
        if bytesPerSecond < 1024 {
            return "\(bytesPerSecond)B/s"
        }
        var scaled = Double(bytesPerSecond)
        var idx = 0
        while scaled >= 1024.0 && idx < compactUnits.count - 1 {
            scaled /= 1024.0
            idx += 1
        }
        if scaled >= 10 {
            return "\(Int64(scaled.rounded()))\(compactUnits[idx])/s"
        }
        return "\(formatOneDecimal(scaled))\(compactUnits[idx])/s"
    }

    @inline(__always)
    private static func formatOneDecimal(_ value: Double) -> String {
        let tenths = Int64((value * 10.0).rounded())
        return "\(tenths / 10).\(tenths % 10)"
    }

    @inline(__always)
    private static func formatTwoDecimals(_ value: Double) -> String {
        let hundredths = Int64((value * 100.0).rounded())
        let frac = hundredths % 100
        return frac < 10 ? "\(hundredths / 100).0\(frac)" : "\(hundredths / 100).\(frac)"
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

    /// Decodes aria2's hex-encoded piece bitfield into per-piece completion flags (MSB first)
    /// directly over UTF-8 bytes with zero per-character String allocations.
    public static func decodeBitfield(_ hex: String, totalPieces: Int) -> [Bool] {
        guard !hex.isEmpty else { return [] }
        let targetCount = totalPieces > 0 ? totalPieces : hex.utf8.count * 4
        var bits: [Bool] = []
        bits.reserveCapacity(targetCount)

        for byte in hex.utf8 {
            let nibble: UInt8
            switch byte {
            case 0x30...0x39: nibble = byte - 0x30       // '0'...'9'
            case 0x41...0x46: nibble = byte - 0x41 + 10  // 'A'...'F'
            case 0x61...0x66: nibble = byte - 0x61 + 10  // 'a'...'f'
            default: continue
            }
            bits.append((nibble & 0x8) != 0)
            bits.append((nibble & 0x4) != 0)
            bits.append((nibble & 0x2) != 0)
            bits.append((nibble & 0x1) != 0)
            if totalPieces > 0 && bits.count >= totalPieces {
                if bits.count > totalPieces {
                    bits.removeLast(bits.count - totalPieces)
                }
                break
            }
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
    /// Supports remote root `/` mapping while rejecting aria2 `[METADATA]` pseudo-paths, unmapped directories
    /// outside `remoteBaseDir`, lexical `..` traversal, and intermediate symlinks escaping `localMountPath`.
    public static func mapToLocalURL(
        remoteFilePath: String,
        remoteBaseDir: String,
        localMountPath: String,
        isLoopback: Bool
    ) -> URL? {
        let cleanFile = remoteFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanFile.isEmpty, !cleanFile.hasPrefix("[METADATA]") else { return nil }

        let cleanMount = localMountPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanMount.isEmpty {
            let trimmedBase = remoteBaseDir.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedBase.isEmpty else { return nil }

            let base = trimmedBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let normFile = cleanFile.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let relative: String
            if base.isEmpty {
                // Explicitly configured remote root "/"
                guard trimmedBase.hasPrefix("/"), cleanFile.hasPrefix("/"), !normFile.isEmpty else {
                    return nil
                }
                relative = normFile
            } else {
                guard normFile.hasPrefix(base + "/") else {
                    return nil
                }
                relative = String(normFile.dropFirst(base.count + 1))
            }
            guard !relative.isEmpty else { return nil }

            let mountURL = URL(fileURLWithPath: cleanMount).standardizedFileURL
            let candidate = mountURL.appendingPathComponent(relative).standardizedFileURL
            let mountPrefix = mountURL.path.hasSuffix("/") ? mountURL.path : mountURL.path + "/"
            guard candidate.path.hasPrefix(mountPrefix) else {
                return nil
            }

            // When the mount exists on disk, resolve intermediate symlinks in the parent directory
            // so a symlink inside the mount cannot escape to an external filesystem path.
            let fm = FileManager.default
            if fm.fileExists(atPath: mountURL.path) {
                let realMount = mountURL.resolvingSymlinksInPath().standardizedFileURL
                let realMountPrefix = realMount.path.hasSuffix("/") ? realMount.path : realMount.path + "/"
                let realParent = candidate.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
                let parentContained = (realParent.path == realMount.path) || realParent.path.hasPrefix(realMountPrefix)
                guard parentContained else {
                    return nil
                }
                if fm.fileExists(atPath: candidate.path) {
                    let realTarget = candidate.resolvingSymlinksInPath().standardizedFileURL
                    guard realTarget.path.hasPrefix(realMountPrefix) else {
                        return nil
                    }
                }
            }
            return candidate
        }

        if isLoopback {
            guard cleanFile.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: cleanFile).standardizedFileURL
        }
        return nil
    }
}
