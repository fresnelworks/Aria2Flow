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
public enum LocalFileCleaner {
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

        for task in tasks {
            let filePaths = task.files.map(\.path).filter { !$0.isEmpty }
            if filePaths.isEmpty {
                continue
            }

            let baseDir = task.dir.isEmpty ? profile.defaultDownloadDir : task.dir
            var mappedAnyForTask = false

            for remotePath in filePaths {
                guard let localURL = ByteFormatting.mapToLocalURL(
                    remoteFilePath: remotePath,
                    remoteBaseDir: baseDir,
                    localMountPath: profile.localMountPath,
                    isLoopback: profile.isLoopback
                ) else {
                    continue
                }
                mappedAnyForTask = true

                // Delete the partial/downloaded file if present
                if visitedPaths.insert(localURL.path).inserted, fm.fileExists(atPath: localURL.path) {
                    if let err = removeSingleItem(at: localURL, fm: fm, preferTrash: preferTrash) {
                        errors.append("\(localURL.lastPathComponent): \(err)")
                    } else {
                        deletedFiles += 1
                    }
                }

                // Delete companion `.aria2` control file if present
                let controlURL = URL(fileURLWithPath: localURL.path + ".aria2")
                if visitedPaths.insert(controlURL.path).inserted, fm.fileExists(atPath: controlURL.path) {
                    if let err = removeSingleItem(at: controlURL, fm: fm, preferTrash: preferTrash) {
                        errors.append("\(controlURL.lastPathComponent): \(err)")
                    } else {
                        deletedControlFiles += 1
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

    private static func removeSingleItem(at url: URL, fm: FileManager, preferTrash: Bool) -> String? {
        if preferTrash {
            do {
                try fm.trashItem(at: url, resultingItemURL: nil)
                return nil
            } catch {
                // Network shares (SMB/NFS) often do not support macOS Trash; fall back to direct removal
            }
        }
        do {
            try fm.removeItem(at: url)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
