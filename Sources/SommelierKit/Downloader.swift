import Foundation

public struct DownloadProgress: Sendable {
    public var bytesReceived: Int64
    public var totalBytes: Int64

    public var fraction: Double? {
        guard totalBytes > 0 else { return nil }
        return min(1, Double(bytesReceived) / Double(totalBytes))
    }

    public var megabytesReceived: Double { Double(bytesReceived) / 1_000_000 }
    public var megabytesTotal: Double { Double(totalBytes) / 1_000_000 }
}

/// Downloads a file with progress reporting, using URLSession.
public enum Downloader {
    public static func download(
        from url: URL,
        to destination: URL,
        progress: ((DownloadProgress) -> Void)? = nil
    ) throws {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 60
        configuration.waitsForConnectivity = true
        // Sommelier keeps no URL cache; this also avoids CFNetwork's cache DB.
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        let delegate = FileDownloadDelegate(destination: destination, progress: progress)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let task = session.downloadTask(with: url)
        task.resume()

        // 10 minute ceiling; large runtimes on slow links still fit.
        let deadline = DispatchTime.now() + .seconds(600)
        if delegate.semaphore.wait(timeout: deadline) == .timedOut {
            task.cancel()
            throw SommelierError.downloadFailed("timed out while downloading \(url.lastPathComponent)")
        }

        if let error = delegate.error {
            throw SommelierError.downloadFailed(error.localizedDescription)
        }
        if let status = delegate.httpStatus, status >= 400 {
            throw SommelierError.downloadFailed("HTTP \(status) for \(url.absoluteString)")
        }
        guard FileManager.default.fileExists(atPath: destination.path) else {
            throw SommelierError.downloadFailed("no file was written for \(url.absoluteString)")
        }
    }
}

private final class FileDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let destination: URL
    let progress: ((DownloadProgress) -> Void)?
    let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var storedError: Error?
    private var storedStatus: Int?

    init(destination: URL, progress: ((DownloadProgress) -> Void)?) {
        self.destination = destination
        self.progress = progress
    }

    var error: Error? { lock.lock(); defer { lock.unlock() }; return storedError }
    var httpStatus: Int? { lock.lock(); defer { lock.unlock() }; return storedStatus }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        progress?(DownloadProgress(bytesReceived: totalBytesWritten, totalBytes: totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        lock.lock()
        storedStatus = status
        lock.unlock()

        guard status < 400 else { return }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            lock.lock()
            storedError = error
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            lock.lock()
            storedError = storedError ?? error
            lock.unlock()
        }
        semaphore.signal()
    }
}
