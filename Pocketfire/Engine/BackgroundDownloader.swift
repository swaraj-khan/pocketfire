import Foundation
import ModelHub
import OSLog

/// Downloads model files with a background `URLSession`, so they keep going while Pocketfire is in the
/// background or suspended, and can resume where they stopped after a failure or cancel.
///
/// Each task's `taskDescription` holds where its file should end up (relative to Application Support),
/// so a download that finishes while the app isn't running still lands in the right place. The file is
/// moved to a `.download` staging name; `ModelStore` checks its checksum before putting it in place.
final class BackgroundDownloader: NSObject, @unchecked Sendable {
    static let shared = BackgroundDownloader()
    static let sessionIdentifier = "com.swarajkhan.pocketfire.model-downloads"

    private static let logger = Logger(subsystem: "com.swarajkhan.pocketfire", category: "Downloads")
    private let lock = NSLock()
    private var waiters: [Int: CheckedContinuation<Void, Error>] = [:]
    private var progressHandlers: [Int: @Sendable (Int64) -> Void] = [:]
    /// Result of moving the file, recorded in `didFinishDownloadingTo` and delivered in `didCompleteWithError`.
    private var outcomes: [Int: Error?] = [:]
    /// Tasks that finished before anyone was waiting for them (e.g. cancelled while starting).
    private var earlyResults: [Int: Error?] = [:]
    /// Set by the app delegate when iOS wakes Pocketfire to finish background downloads.
    private var systemCompletionHandler: (@Sendable () -> Void)?

    /// Created once in `init` (not lazily): the async methods run off the main thread, and a lazy property
    /// raced from two threads could create two sessions with the same background identifier.
    private var session: URLSession!

    override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    /// Hands over the completion handler from `application(_:handleEventsForBackgroundURLSession:…)`.
    func handleBackgroundEvents(completionHandler: @escaping @Sendable () -> Void) {
        // The session already exists (created with `shared`), so its pending events are delivered to it.
        lock.withLock { systemCompletionHandler = completionHandler }
    }

    /// Relative paths (see `relativePath(for:)`) of files that are still downloading in the background.
    func activeDownloads() async -> Set<String> {
        let tasks = await session.allTasks
        return Set(tasks.filter { $0.state == .running || $0.state == .suspended }.compactMap(\.taskDescription))
    }

    /// Downloads `request` into `staging`. Reuses a download already running for that file (e.g. one that
    /// continued while the app was closed), or resumes from `resumeData` if a previous attempt left some.
    ///
    /// On cancellation or failure, the bytes received so far are saved to `resumeDataURL` for next time.
    func download(
        _ request: URLRequest,
        to staging: URL,
        resumeDataURL: URL,
        onBytes: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let description = Self.relativePath(for: staging)
        let existing = await session.allTasks.first { $0.taskDescription == description && $0.state == .running }

        let task: URLSessionTask
        if let existing {
            task = existing
        } else if let resumeData = try? Data(contentsOf: resumeDataURL) {
            try? FileManager.default.removeItem(at: resumeDataURL)
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: request)
        }
        task.taskDescription = description
        let id = task.taskIdentifier

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let early: Error?? = lock.withLock {
                    if let result = earlyResults.removeValue(forKey: id) { return .some(result) }
                    waiters[id] = continuation
                    progressHandlers[id] = onBytes
                    return .none
                }
                if let early {
                    if let error = early { continuation.resume(throwing: error) } else { continuation.resume() }
                    return
                }
                if task.state == .suspended { task.resume() }
            }
        } onCancel: {
            // Keep what arrived so the next attempt picks up from here.
            (task as? URLSessionDownloadTask)?.cancel { data in
                if let data { try? data.write(to: resumeDataURL) }
            }
        }
    }

    /// Stops every transfer, including ones that kept running while Pocketfire was closed, and keeps
    /// resume data next to each staging file. Used when offline mode is turned on.
    func stopAll() async {
        for task in await session.allTasks {
            guard let download = task as? URLSessionDownloadTask, let description = task.taskDescription else {
                task.cancel()
                continue
            }
            let resumeURL = ModelStore.resumeDataURL(forStaging: Self.absoluteURL(forRelativePath: description))
            if let data = await download.cancelByProducingResumeData() {
                try? data.write(to: resumeURL)
            }
        }
    }

    /// Cancels the transfers writing under `prefix` (a path from `relativePath(for:)`), without keeping
    /// resume data. Used when a download is refused and its files are thrown away.
    func cancel(underRelativePath prefix: String) async {
        for task in await session.allTasks where task.taskDescription?.hasPrefix(prefix) == true {
            task.cancel()
        }
    }

    /// Paths are stored relative to Application Support, because the app's container path can change
    /// between launches (for example after an update).
    static func relativePath(for url: URL) -> String {
        let base = URL.applicationSupportDirectory.standardizedFileURL.path(percentEncoded: false)
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }

    static func absoluteURL(forRelativePath path: String) -> URL {
        URL.applicationSupportDirectory.appending(path: path)
    }

    private func finish(_ id: Int, with error: Error?) {
        let waiter = lock.withLock {
            progressHandlers[id] = nil
            let waiter = waiters.removeValue(forKey: id)
            if waiter == nil { earlyResults[id] = .some(error) }
            return waiter
        }
        if let error { waiter?.resume(throwing: error) } else { waiter?.resume() }
    }
}

extension BackgroundDownloader: URLSessionDownloadDelegate {
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        let handler = lock.withLock { progressHandlers[downloadTask.taskIdentifier] }
        handler?(totalBytesWritten)
    }

    /// The temporary file is deleted when this returns, so it has to be moved here and now.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let outcome: Error?
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            outcome = HuggingFaceError.gated
        } else if !(200..<300).contains(status) {
            // 206 Partial Content is the normal answer to a resumed download.
            outcome = ModelStore.StoreError.http(status)
        } else if let description = downloadTask.taskDescription {
            let destination = Self.absoluteURL(forRelativePath: description)
            do {
                let fileManager = FileManager.default
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try? fileManager.removeItem(at: destination)
                try fileManager.moveItem(at: location, to: destination)
                outcome = nil
            } catch {
                outcome = error
            }
        } else {
            outcome = ModelStore.StoreError.http(status)
        }
        lock.withLock { outcomes[downloadTask.taskIdentifier] = outcome }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskIdentifier
        let moveOutcome = lock.withLock { outcomes.removeValue(forKey: id) } ?? nil
        if let error {
            let nsError = error as NSError
            // A dropped connection leaves resume data; save it next to the staging file.
            if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data,
               let description = task.taskDescription {
                let resumeURL = ModelStore.resumeDataURL(forStaging: Self.absoluteURL(forRelativePath: description))
                try? data.write(to: resumeURL)
            }
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                finish(id, with: CancellationError())
            } else {
                Self.logger.error("Download failed: \(error.localizedDescription, privacy: .public)")
                finish(id, with: error)
            }
        } else {
            finish(id, with: moveOutcome)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = lock.withLock {
            defer { systemCompletionHandler = nil }
            return systemCompletionHandler
        }
        DispatchQueue.main.async { handler?() }
    }
}
