import Darwin
import Foundation

public struct FileDeletionReport: Sendable, Equatable {
    public let deletedFileCount: Int
    public let deletedControlFileCount: Int
    public let unmappedTaskCount: Int
    public let errors: [String]

    public init(
        deletedFileCount: Int = 0,
        deletedControlFileCount: Int = 0,
        unmappedTaskCount: Int = 0,
        errors: [String] = []
    ) {
        self.deletedFileCount = deletedFileCount
        self.deletedControlFileCount = deletedControlFileCount
        self.unmappedTaskCount = unmappedTaskCount
        self.errors = errors
    }
}

/// Safely removes local (or mount-mapped NAS) partial download files and `.aria2` control files.
/// Uses descriptor-relative `openat(..., O_NOFOLLOW)` + `fstatat(..., AT_SYMLINK_NOFOLLOW)` + `unlinkat(..., 0)`
/// so intermediate symlinks cannot escape a configured mount root and directories can never be deleted.
public enum LocalFileCleaner {
    private enum RemovalOutcome {
        case deleted
        case skipped
        case failed(String)
    }

    public static func deleteFiles(
        for tasks: [DownloadTask],
        profile: ServerProfile,
        preferTrash: Bool = true
    ) -> FileDeletionReport {
        let fm = FileManager.default
        var deletedFiles = 0
        var deletedControlFiles = 0
        var unmappedTasks = 0
        var errors: [String] = []
        var visitedPaths: Set<String> = []

        let cleanMount = profile.localMountPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let configuredMountURL: URL? = cleanMount.isEmpty
            ? nil
            : URL(fileURLWithPath: cleanMount).standardizedFileURL

        for task in tasks {
            let filePaths = task.files.map(\.path).filter { !$0.isEmpty && !$0.hasPrefix("[METADATA]") }
            if filePaths.isEmpty {
                continue
            }

            var mappedAnyForTask = false

            for remotePath in filePaths {
                guard let localURL = profile.localFileURL(forRemotePath: remotePath, taskDir: task.dir) else {
                    continue
                }
                mappedAnyForTask = true

                if visitedPaths.insert(localURL.path).inserted {
                    switch removeRegularFileSafely(at: localURL, configuredMountURL: configuredMountURL, fm: fm, preferTrash: preferTrash) {
                    case .deleted:
                        deletedFiles += 1
                    case .skipped:
                        break
                    case .failed(let err):
                        errors.append("\(localURL.lastPathComponent): \(err)")
                    }
                }

                let controlURL = URL(fileURLWithPath: localURL.path + ".aria2")
                if visitedPaths.insert(controlURL.path).inserted {
                    switch removeRegularFileSafely(at: controlURL, configuredMountURL: configuredMountURL, fm: fm, preferTrash: preferTrash) {
                    case .deleted:
                        deletedControlFiles += 1
                    case .skipped:
                        break
                    case .failed(let err):
                        errors.append("\(controlURL.lastPathComponent): \(err)")
                    }
                }
            }

            if !mappedAnyForTask {
                unmappedTasks += 1
            }
        }

        return FileDeletionReport(
            deletedFileCount: deletedFiles,
            deletedControlFileCount: deletedControlFiles,
            unmappedTaskCount: unmappedTasks,
            errors: errors
        )
    }

    /// Removes a regular file pinned by directory file descriptors.
    /// - For mounted remote shares (`configuredMountURL != nil`), walks every relative subdirectory component
    ///   from the opened mount root with `O_DIRECTORY | O_NOFOLLOW` and unlinks via `unlinkat(parentFD, leaf, 0)`
    ///   (eliminating pathname TOCTOU, never following intermediate symlinks, and refusing directories atomically).
    /// - For local loopback files (`configuredMountURL == nil`), verifies `S_IFREG` via `fstatat(..., AT_SYMLINK_NOFOLLOW)`,
    ///   attempts macOS Trash when `preferTrash` is true, and falls back to `unlinkat(parentFD, leaf, 0)`.
    private static func removeRegularFileSafely(
        at url: URL,
        configuredMountURL: URL?,
        fm: FileManager,
        preferTrash: Bool
    ) -> RemovalOutcome {
        let leafName = url.lastPathComponent
        guard !leafName.isEmpty, leafName != ".", leafName != ".." else {
            return .skipped
        }

        if let mountURL = configuredMountURL {
            let mountPrefix = mountURL.path.hasSuffix("/") ? mountURL.path : mountURL.path + "/"
            let parentPath = url.standardizedFileURL.deletingLastPathComponent().path
            let relativeParentPath: String
            if parentPath == mountURL.path {
                relativeParentPath = ""
            } else if parentPath.hasPrefix(mountPrefix) {
                relativeParentPath = String(parentPath.dropFirst(mountPrefix.count))
            } else {
                return .skipped
            }

            let rootFD = Darwin.open(mountURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard rootFD >= 0 else { return .skipped }
            // `openSubdirectoryNoFollow` takes ownership of `rootFD` and closes it on failure.
            guard let parentFD = openSubdirectoryNoFollow(from: rootFD, relativePath: relativeParentPath) else {
                return .skipped
            }
            defer { _ = Darwin.close(parentFD) }

            return removePinnedRegularAt(parentFD: parentFD, leafName: leafName, fm: fm, preferTrash: preferTrash)
        }

        // Local loopback path
        let parentPath = url.deletingLastPathComponent().path
        let parentFD = Darwin.open(parentPath, O_RDONLY | O_DIRECTORY)
        guard parentFD >= 0 else { return .skipped }
        defer { _ = Darwin.close(parentFD) }

        return removePinnedRegularAt(parentFD: parentFD, leafName: leafName, fm: fm, preferTrash: preferTrash)
    }

    /// Walks each directory component under `rootFD` with `O_DIRECTORY | O_NOFOLLOW`.
    /// Takes ownership of `rootFD` and closes intermediate descriptors, returning the final parent FD or `nil`.
    private static func openSubdirectoryNoFollow(from rootFD: Int32, relativePath: String) -> Int32? {
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var currentFD = rootFD
        for component in components {
            if component == "." || component == ".." {
                _ = Darwin.close(currentFD)
                return nil
            }
            let nextFD = Darwin.openat(currentFD, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            _ = Darwin.close(currentFD)
            guard nextFD >= 0 else {
                return nil
            }
            currentFD = nextFD
        }
        return currentFD
    }

    /// Removes a regular file inside the already-pinned `parentFD`.
    /// When `preferTrash` is true, resolves the pinned `parentFD`'s kernel path (`F_GETPATH`), confirms
    /// the entry is still a regular file (`S_IFREG`), tries macOS Trash, and falls back to kernel-atomic
    /// `unlinkat(parentFD, leafName, 0)` (which never removes directories) when Trash is unavailable (e.g. SMB/NFS).
    private static func removePinnedRegularAt(
        parentFD: Int32,
        leafName: String,
        fm: FileManager,
        preferTrash: Bool
    ) -> RemovalOutcome {
        var st = Darwin.stat()
        guard Darwin.fstatat(parentFD, leafName, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
            return .skipped
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return .skipped
        }

        if preferTrash, let pinnedParentPath = pathForDescriptor(parentFD) {
            let pinnedFileURL = URL(fileURLWithPath: pinnedParentPath, isDirectory: true)
                .appendingPathComponent(leafName, isDirectory: false)
            var recheck = Darwin.stat()
            if Darwin.fstatat(parentFD, leafName, &recheck, AT_SYMLINK_NOFOLLOW) == 0,
               (recheck.st_mode & S_IFMT) == S_IFREG,
               recheck.st_dev == st.st_dev,
               recheck.st_ino == st.st_ino {
                do {
                    try fm.trashItem(at: pinnedFileURL, resultingItemURL: nil)
                    return .deleted
                } catch {
                    // Network shares (SMB/NFS) often do not support Trash; fall through to unlinkat
                }
            }
        }

        return unlinkRegularAt(parentFD: parentFD, leafName: leafName)
    }

    private static func pathForDescriptor(_ fd: Int32) -> String? {
        var buf = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
        guard Darwin.fcntl(fd, F_GETPATH, &buf) == 0 else {
            return nil
        }
        let end = buf.firstIndex(of: 0) ?? buf.endIndex
        return String(decoding: buf[..<end], as: UTF8.self)
    }

    private static func unlinkRegularAt(parentFD: Int32, leafName: String) -> RemovalOutcome {
        var st = Darwin.stat()
        guard Darwin.fstatat(parentFD, leafName, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
            return .skipped
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return .skipped
        }
        // `unlinkat` without `AT_REMOVEDIR` is kernel-guaranteed never to remove a directory.
        if Darwin.unlinkat(parentFD, leafName, 0) == 0 {
            return .deleted
        }
        let err = errno
        if err == ENOENT {
            return .skipped
        }
        if err == EISDIR || err == EPERM {
            return .skipped
        }
        return .failed(String(cString: strerror(err)))
    }
}
