import Aria2Core
import SwiftUI
import UniformTypeIdentifiers

struct AddDownloadSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlsText: String = ""
    @State private var selectedFiles: [URL] = []
    @State private var downloadDir: String = ""
    @State private var maxDownloadLimit: String = ""
    @State private var splitCount: String = ""
    @State private var customFilename: String = ""
    @State private var addPaused: Bool = false
    @State private var customOptionsText: String = ""
    @State private var showCustomOptions: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var isSubmitting: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr(store.isZH, "Add Download", "添加下载"))
                    .font(.headline)
                Spacer()
                Text(store.selectedProfile.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
            .padding()

            Divider()

            Form {
                Section(tr(store.isZH, "URLs / Magnet Links (one per line)", "下载链接 / 磁力链（每行一个）")) {
                    TextEditor(text: $urlsText)
                        .font(.body.monospaced())
                        .frame(minHeight: 96, maxHeight: 140)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                        .disabled(isSubmitting)

                    HStack {
                        Button {
                            showFileImporter = true
                        } label: {
                            Label(tr(store.isZH, "Choose .torrent / .metalink…", "选择 .torrent / .metalink…"), systemImage: "doc.badge.plus")
                        }
                        .disabled(isSubmitting)

                        if !selectedFiles.isEmpty {
                            Text("\(selectedFiles.count) \(tr(store.isZH, "file(s) attached", "个文件已附加"))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button(tr(store.isZH, "Clear", "清空")) {
                                selectedFiles.removeAll()
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                            .disabled(isSubmitting)
                        }
                        Spacer()
                    }

                    if !selectedFiles.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(selectedFiles, id: \.self) { file in
                                Label(file.lastPathComponent, systemImage: "doc.fill")
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Section(tr(store.isZH, "Options (Optional)", "下载选项（可选）")) {
                    TextField(tr(store.isZH, "Save Directory", "保存目录"), text: $downloadDir, prompt: Text(store.selectedProfile.defaultDownloadDir.isEmpty ? "/downloads" : store.selectedProfile.defaultDownloadDir))
                    TextField(tr(store.isZH, "Output Filename (single URL)", "自定义文件名（单链接）"), text: $customFilename)
                    HStack {
                        TextField(tr(store.isZH, "Speed Limit (e.g. 5M)", "限速（如 5M）"), text: $maxDownloadLimit)
                        TextField(tr(store.isZH, "Split (e.g. 8)", "分片数（如 8）"), text: $splitCount)
                    }
                    Toggle(tr(store.isZH, "Add in Paused State", "添加后保持暂停"), isOn: $addPaused)

                    DisclosureGroup(
                        tr(store.isZH, "Custom aria2 Options (key=value)", "自定义 aria2 参数（key=value）"),
                        isExpanded: $showCustomOptions
                    ) {
                        TextEditor(text: $customOptionsText)
                            .font(.caption.monospaced())
                            .frame(minHeight: 56, maxHeight: 88)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                        Text(tr(store.isZH, "One per line, e.g. referer=https://example.com or header=Cookie: id=1", "每行一项，如 referer=https://example.com 或 header=Cookie: id=1"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(tr(store.isZH, "Cancel", "取消")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    submit()
                } label: {
                    if isSubmitting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(tr(store.isZH, "Start Download", "开始下载"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isSubmitting || (parsedURIs.isEmpty && selectedFiles.isEmpty))
            }
            .padding()
        }
        .frame(width: 540, height: 470)
        .onAppear {
            downloadDir = store.selectedProfile.defaultDownloadDir
            consumePendingDrops(allowClipboardFallback: true)
        }
        .onChange(of: store.pendingDroppedURIs) { _, _ in
            consumePendingDrops(allowClipboardFallback: false)
        }
        .onChange(of: store.pendingDroppedFiles) { _, _ in
            consumePendingDrops(allowClipboardFallback: false)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "torrent") ?? .data,
                UTType(filenameExtension: "metalink") ?? .data,
                UTType(filenameExtension: "meta4") ?? .data,
            ],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                var seen = Set(selectedFiles)
                for url in urls where seen.insert(url).inserted {
                    selectedFiles.append(url)
                }
            }
        }
    }

    private var parsedURIs: [String] {
        urlsText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func consumePendingDrops(allowClipboardFallback: Bool) {
        if !store.pendingDroppedURIs.isEmpty {
            var merged = parsedURIs
            var seen = Set(merged)
            for uri in store.pendingDroppedURIs where seen.insert(uri).inserted {
                merged.append(uri)
            }
            urlsText = merged.joined(separator: "\n")
            store.pendingDroppedURIs.removeAll()
        } else if allowClipboardFallback
                    && urlsText.isEmpty
                    && store.pendingDroppedFiles.isEmpty
                    && selectedFiles.isEmpty,
                  let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  ["http://", "https://", "ftp://", "sftp://", "magnet:?"].contains(where: { clip.lowercased().hasPrefix($0) }) {
            urlsText = clip
        }
        if !store.pendingDroppedFiles.isEmpty {
            var seen = Set(selectedFiles)
            for file in store.pendingDroppedFiles where seen.insert(file).inserted {
                selectedFiles.append(file)
            }
            store.pendingDroppedFiles.removeAll()
        }
    }

    private func submit() {
        isSubmitting = true
        var opts: [String: String] = [:]
        let trimmedDir = downloadDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDir.isEmpty { opts["dir"] = trimmedDir }
        let trimmedOut = customFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedOut.isEmpty && parsedURIs.count == 1 { opts["out"] = trimmedOut }
        let trimmedLimit = maxDownloadLimit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLimit.isEmpty { opts["max-download-limit"] = trimmedLimit }
        let trimmedSplit = splitCount.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSplit.isEmpty { opts["split"] = trimmedSplit }
        if addPaused { opts["pause"] = "true" }
        for (k, v) in Aria2OptionCatalog.parseCustomOptions(customOptionsText) {
            opts[k] = v
        }

        let submittedURIs = parsedURIs
        let submittedFiles = selectedFiles
        Task {
            let result = await store.addDownloads(uris: submittedURIs, torrentFiles: submittedFiles, options: opts)
            isSubmitting = false

            // Remove accepted items by exact occurrence count so duplicate unsubmitted entries and
            // concurrently dropped/edited entries are preserved cleanly.
            let acceptedURICount = max(0, submittedURIs.count - result.remainingURIs.count)
            if acceptedURICount > 0 {
                var toDrop: [String: Int] = [:]
                for uri in submittedURIs.prefix(acceptedURICount) {
                    toDrop[uri, default: 0] += 1
                }
                let updatedURIs = parsedURIs.filter { uri in
                    if let c = toDrop[uri], c > 0 {
                        toDrop[uri] = c - 1
                        return false
                    }
                    return true
                }
                urlsText = updatedURIs.joined(separator: "\n")
            }
            let acceptedFileCount = max(0, submittedFiles.count - result.remainingFiles.count)
            if acceptedFileCount > 0 {
                var filesToDrop: [URL: Int] = [:]
                for file in submittedFiles.prefix(acceptedFileCount) {
                    filesToDrop[file, default: 0] += 1
                }
                selectedFiles = selectedFiles.filter { file in
                    if let c = filesToDrop[file], c > 0 {
                        filesToDrop[file] = c - 1
                        return false
                    }
                    return true
                }
            }

            if result.succeededAll && parsedURIs.isEmpty && selectedFiles.isEmpty {
                dismiss()
            }
        }
    }
}
