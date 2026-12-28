import Foundation
import ModelHub

/// Downloads model files from Hugging Face and keeps them in Application Support/Models.
///
/// Each model lives in its own folder (`mlx-community--Qwen3-0.6B-4bit`). Files download into a
/// `.partial` folder that is moved into place only when every file arrived and passed its checksum,
/// then a `.complete` marker is written, so a model is never treated as installed half-way.
///
/// Downloads use a background `URLSession` (`BackgroundDownloader`), so they continue while Pocketfire
/// is in the background. The `.partial` folder is kept when a download stops: finished files stay, and
/// the file in flight keeps resume data, so the next attempt picks up where this one left off.
@MainActor
final class ModelStore {
    enum StoreError: LocalizedError {
        case noWeights
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .noWeights:
                "This repository has no MLX weights (.safetensors), so Pocketfire can't run it."
            case .http(let status):
                "The download failed (HTTP \(status)). Check your connection and try again."
            }
        }
    }

    let root: URL
    private let client: HuggingFaceClient
    private let downloader: BackgroundDownloader
    private static let marker = ".complete"

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Models", directoryHint: .isDirectory),
         client: HuggingFaceClient = HuggingFaceClient(),
         downloader: BackgroundDownloader = .shared) {
        self.root = root
        self.client = client
        self.downloader = downloader
    }

    func folder(for modelID: String) -> URL {
        root.appending(path: ModelFiles.folderName(for: modelID), directoryHint: .isDirectory)
    }

    private func partialFolder(for modelID: String) -> URL {
        root.appending(path: ".partial-\(ModelFiles.folderName(for: modelID))", directoryHint: .isDirectory)
    }

    func isInstalled(_ modelID: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: modelID).appending(path: Self.marker).path(percentEncoded: false))
    }

    /// True when an earlier download of this model stopped part-way and can be resumed.
    func hasPartialDownload(_ modelID: String) -> Bool {
        FileManager.default.fileExists(atPath: partialFolder(for: modelID).path(percentEncoded: false))
    }

    /// Models whose files are still downloading in the background, e.g. after the app was closed mid-download.
    func modelsDownloadingInBackground() async -> Set<String> {
        let active = await downloader.activeDownloads()
        let prefix = BackgroundDownloader.relativePath(for: root)
        var folders: Set<String> = []
        for path in active where path.hasPrefix(prefix) {
            // "<root>/.partial-<folder>/<file>.download" → "<folder>"
            let rest = path.dropFirst(prefix.count).drop { $0 == "/" }
            if let first = rest.split(separator: "/").first, first.hasPrefix(".partial-") {
                folders.insert(String(first.dropFirst(".partial-".count)))
            }
        }
        return folders
    }

    /// Stops every model download, including background ones the app isn't tracking. See `NetworkPolicy`.
    func stopBackgroundDownloads() async {
        await downloader.stopAll()
    }

    /// Where the bytes received so far are kept when a file download stops.
    nonisolated static func resumeDataURL(forStaging staging: URL) -> URL {
        staging.deletingPathExtension().appendingPathExtension("resume")
    }

    /// Downloads every file the model needs, verifying each against its Hugging Face checksum.
    /// `progress` gets values from 0 to 1, weighted by bytes. Throws `CancellationError` if the calling
    /// task is cancelled; finished files and resume data are kept so a later call continues.
    func download(
        modelID: String,
        token: String?,
        allowCellular: Bool,
        checkContentPolicy: Bool = true,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        try NetworkPolicy.ensureAllowed()
        // Checked here, where every download starts, so resumed downloads and models added before
        // the policy can't get around it. Pocketfire's own picks skip it, so a tag added on Hugging
        // Face can't make a curated model undownloadable while its Download button is showing.
        if checkContentPolicy {
            do {
                try await client.ensureAllowed(repo: modelID, token: token)
            } catch let error as ContentPolicy.BlockedError {
                // A transfer may still be running from before the app was closed. Stop it and throw
                // away what arrived, so nothing of the model is left behind.
                await downloader.cancel(underRelativePath: BackgroundDownloader.relativePath(for: partialFolder(for: modelID)))
                discardPartialDownload(modelID)
                throw error
            }
        }
        let fileManager = FileManager.default
        let files = ModelFiles.required(from: try await client.listFiles(repo: modelID, token: token))
        guard files.contains(where: { $0.path.hasSuffix(".safetensors") }) else { throw StoreError.noWeights }

        let partial = partialFolder(for: modelID)
        try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)
        excludeFromBackup(partial)

        let totalBytes = max(files.reduce(0) { $0 + $1.size }, 1)
        var finishedBytes: Int64 = 0
        for file in files {
            try Task.checkCancellation()
            let destination = partial.appending(path: file.path)
            let staging = destination.appendingPathExtension("download")

            // Already downloaded and verified by an earlier attempt.
            if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                finishedBytes += file.size
                progress(Double(finishedBytes) / Double(totalBytes))
                continue
            }

            // A background download may have finished while Pocketfire wasn't running.
            if !fileManager.fileExists(atPath: staging.path(percentEncoded: false)) {
                var request = HuggingFaceClient.authorize(
                    URLRequest(url: ModelFiles.downloadURL(repo: modelID, path: file.path)), token: token
                )
                request.allowsCellularAccess = allowCellular
                let bytesBeforeFile = finishedBytes
                try await downloader.download(
                    request, to: staging, resumeDataURL: Self.resumeDataURL(forStaging: staging)
                ) { received in
                    Task { @MainActor in progress(Double(bytesBeforeFile + received) / Double(totalBytes)) }
                }
            }

            try await Self.verify(staging, file: file)
            try fileManager.moveItem(at: staging, to: destination)
            finishedBytes += file.size
            progress(Double(finishedBytes) / Double(totalBytes))
        }

        // Resume data written late by a paused attempt isn't part of the model.
        let leftovers = (try? fileManager.contentsOfDirectory(at: partial, includingPropertiesForKeys: nil)) ?? []
        for url in leftovers where url.pathExtension == "resume" || url.pathExtension == "download" {
            try? fileManager.removeItem(at: url)
        }

        let destination = folder(for: modelID)
        try? fileManager.removeItem(at: destination)
        try fileManager.moveItem(at: partial, to: destination)
        try Data().write(to: destination.appending(path: Self.marker))
        excludeFromBackup(destination)
    }

    /// Checks a downloaded file's checksum off the main thread. A file that doesn't match is deleted,
    /// so the next attempt downloads it again.
    private static func verify(_ url: URL, file: RepoFile) async throws {
        guard let expected = file.expectedChecksum else { return }
        do {
            try await Task.detached(priority: .utility) {
                try FileChecksum.verify(url, matches: expected, fileName: file.path)
            }.value
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    func delete(modelID: String) {
        try? FileManager.default.removeItem(at: folder(for: modelID))
        discardPartialDownload(modelID)
    }

    /// Throws away a stopped download, including its resume data.
    func discardPartialDownload(_ modelID: String) {
        try? FileManager.default.removeItem(at: partialFolder(for: modelID))
    }

    /// A file in a downloaded model's folder.
    struct StoredFile: Identifiable, Hashable, Sendable {
        var id: String { name }
        let name: String
        let bytes: Int64
        /// Needed to load the model; deleting it would break the model.
        let isNeeded: Bool
    }

    /// The files of a downloaded model, largest first.
    func files(for modelID: String) -> [StoredFile] {
        let folder = folder(for: modelID)
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
        else { return [] }
        return urls.compactMap { url -> StoredFile? in
            let name = url.lastPathComponent
            guard name != Self.marker, (try? url.resourceValues(forKeys: Set(keys)))?.isRegularFile == true else { return nil }
            let bytes = Int64((try? url.resourceValues(forKeys: Set(keys)))?.totalFileAllocatedSize ?? 0)
            return StoredFile(name: name, bytes: bytes, isNeeded: ModelFiles.isNeededToRun(name))
        }
        .sorted { $0.bytes > $1.bytes }
    }

    /// Deletes one optional file from a downloaded model. Files the model needs can't be deleted.
    func deleteFile(named name: String, modelID: String) throws {
        guard !ModelFiles.isNeededToRun(name), name != Self.marker, !name.contains("/") else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try FileManager.default.removeItem(at: folder(for: modelID).appending(path: name))
    }

    /// Bytes kept by a stopped download that can be resumed.
    func partialDownloadBytes(modelID: String) -> Int64 {
        Self.allocatedSize(of: partialFolder(for: modelID))
    }

    /// Bytes on disk for a downloaded model.
    func sizeOnDisk(modelID: String) -> Int64 {
        Self.allocatedSize(of: folder(for: modelID))
    }

    private static func allocatedSize(of folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys)
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    /// Model weights can be re-downloaded, so they don't belong in iCloud or computer backups.
    private func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
