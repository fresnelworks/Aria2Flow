import Foundation

/// Hierarchical file or folder node used to display multi-file torrents cleanly.
public struct FileTreeNode: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let file: DownloadFile?
    public let children: [FileTreeNode]

    public var isFolder: Bool { file == nil }

    public var totalLength: Int64 {
        if let file { return file.length }
        return children.reduce(0) { $0 + $1.totalLength }
    }

    public var completedLength: Int64 {
        if let file { return file.completedLength }
        return children.reduce(0) { $0 + $1.completedLength }
    }

    public var progress: Double {
        guard totalLength > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completedLength) / Double(totalLength)))
    }

    public var leafFileIndices: [Int] {
        if let file { return [file.index] }
        return children.flatMap(\.leafFileIndices)
    }

    public init(id: String, name: String, file: DownloadFile? = nil, children: [FileTreeNode] = []) {
        self.id = id
        self.name = name
        self.file = file
        self.children = children
    }
}

public enum FileTreeBuilder {
    /// Builds a folder/file tree from flat aria2 `DownloadFile` paths.
    /// Strips `baseDir` (or any leading slashes) and groups nested paths into sorted folders-first nodes.
    public static func build(files: [DownloadFile], baseDir: String = "") -> [FileTreeNode] {
        guard !files.isEmpty else { return [] }

        let normalizedBase: String = {
            let trimmed = baseDir.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "" }
            return trimmed.hasSuffix("/") ? trimmed : trimmed + "/"
        }()

        final class MutableNode {
            let id: String
            let name: String
            var file: DownloadFile?
            var children: [String: MutableNode] = [:]

            init(id: String, name: String) {
                self.id = id
                self.name = name
            }

            func freeze() -> FileTreeNode {
                let frozenChildren = children.values
                    .map { $0.freeze() }
                    .sorted { lhs, rhs in
                        if lhs.isFolder != rhs.isFolder {
                            return lhs.isFolder
                        }
                        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                    }
                return FileTreeNode(id: id, name: name, file: file, children: frozenChildren)
            }
        }

        let root = MutableNode(id: "", name: "")

        for file in files {
            var relative = file.path
            if !normalizedBase.isEmpty && relative.hasPrefix(normalizedBase) {
                relative = String(relative.dropFirst(normalizedBase.count))
            }
            let components = relative
                .split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)

            let parts = components.isEmpty ? [file.fileName] : components
            var current = root
            var pathSoFar = ""

            for (idx, part) in parts.enumerated() {
                let isLast = (idx == parts.count - 1)
                pathSoFar = pathSoFar.isEmpty ? part : "\(pathSoFar)/\(part)"
                let nodeKey = isLast ? "\(pathSoFar)#\(file.index)" : pathSoFar

                let child: MutableNode
                if let existing = current.children[nodeKey] {
                    child = existing
                } else {
                    let created = MutableNode(id: nodeKey, name: part)
                    current.children[nodeKey] = created
                    child = created
                }

                if isLast {
                    child.file = file
                }
                current = child
            }
        }

        return root.freeze().children
    }

    /// Returns true if the file list contains at least one nested directory level.
    public static func hasNestedFolders(_ nodes: [FileTreeNode]) -> Bool {
        nodes.contains { $0.isFolder }
    }
}
