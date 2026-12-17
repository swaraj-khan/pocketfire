import Foundation
import ModelHub

/// Downloads model files from Hugging Face and keeps them in Application Support/Models.
///
/// Each model lives in its own folder (`mlx-community--Qwen3-0.6B-4bit`). Files download into a
/// `.partial` folder that is moved into place only when every file arrived, then a `.complete` marker
/// is written, so a model is never treated as installed half-way.
///
/// Known limit: downloads run while Pocketfire is open. A background `URLSession` is a follow-up.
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
    private static let marker = ".complete"

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Models", directoryHint: .isDirectory),
         client: HuggingFaceClient = HuggingFaceClient()) {
        self.root = root
        self.client = client
    }

    func folder(for modelID: String) -> URL {
        root.appending(path: ModelFiles.folderName(for: modelID), directoryHint: .isDirectory)
    }

    func isInstalled(_ modelID: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: modelID).appending(path: Self.marker).path(percentEncoded: false))
    }

    /// Downloads every file the model needs. `progress` gets values from 0 to 1, weighted by bytes.
    /// Throws `CancellationError` if the calling task is cancelled; partial files are removed either way.
    func download(
        modelID: String,
        token: String?,
        allowCellular: Bool,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        try NetworkPolicy.ensureAllowed()
        let fileManager = FileManager.default
        let files = ModelFiles.required(from: try await client.listFiles(repo: modelID, token: token))
        guard files.contains(where: { $0.path.hasSuffix(".safetensors") }) else { throw StoreError.noWeights }

        let partial = root.appending(path: ".partial-\(ModelFiles.folderName(for: modelID))", directoryHint: .isDirectory)
        try? fileManager.removeItem(at: partial)
        try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)

        let configuration = URLSessionConfiguration.default
        configuration.allowsCellularAccess = allowCellular
        configuration.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        do {
            let totalBytes = max(files.reduce(0) { $0 + $1.size }, 1)
            var finishedBytes: Int64 = 0
            for file in files {
                try Task.checkCancellation()
                let request = HuggingFaceClient.authorize(
                    URLRequest(url: ModelFiles.downloadURL(repo: modelID, path: file.path)), token: token
                )
                // Copy the running total so the progress closure doesn't capture a variable that changes later.
                let bytesBeforeFile = finishedBytes
                let downloaded = try await Self.downloadFile(request, session: session) { received in
                    progress(Double(bytesBeforeFile + received) / Double(totalBytes))
                }
                try fileManager.moveItem(at: downloaded, to: partial.appending(path: file.path))
                finishedBytes += file.size
                progress(Double(finishedBytes) / Double(totalBytes))
            }

            let destination = folder(for: modelID)
            try? fileManager.removeItem(at: destination)
            try fileManager.moveItem(at: partial, to: destination)
            try Data().write(to: destination.appending(path: Self.marker))
            excludeFromBackup(destination)
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }

    func delete(modelID: String) {
        try? FileManager.default.removeItem(at: folder(for: modelID))
    }

    /// Bytes on disk for a downloaded model.
    func sizeOnDisk(modelID: String) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder(for: modelID), includingPropertiesForKeys: Array(keys)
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

    /// Downloads one file, reporting bytes received about five times a second.
    private static func downloadFile(
        _ request: URLRequest,
        session: URLSession,
        onBytes: @escaping @MainActor (Int64) -> Void
    ) async throws -> URL {
        let capture = TaskCapture()
        let poller = Task { @MainActor in
            while !Task.isCancelled {
                if let received = capture.task?.countOfBytesReceived {
                    onBytes(received)
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { poller.cancel() }

        let (location, response) = try await session.download(for: request, delegate: capture)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            try? FileManager.default.removeItem(at: location)
            if status == 401 || status == 403 { throw HuggingFaceError.gated }
            throw StoreError.http(status)
        }
        return location
    }
}

/// Grabs the `URLSessionTask` behind an async download so its byte count can be read for progress.
private final class TaskCapture: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var captured: URLSessionTask?

    var task: URLSessionTask? { lock.withLock { captured } }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        lock.withLock { captured = task }
    }
}
