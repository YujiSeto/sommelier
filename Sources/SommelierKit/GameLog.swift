import Foundation

/// Append-only log for one game launch.
public final class GameLog: @unchecked Sendable {
    public let url: URL
    private let handle: FileHandle
    private let lock = NSLock()
    private var closed = false

    public init(bottleID: String, header: [String]) throws {
        let directory = AppPaths.logDirectory(bottleID: bottleID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = formatter.string(from: Date())

        var candidate = directory.appendingPathComponent("\(stamp).log")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stamp)-\(suffix).log")
            suffix += 1
        }
        self.url = candidate

        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: url) else {
            throw SommelierError.io("Could not create a log file at \(url.path)")
        }
        self.handle = handle
        append(header.joined(separator: "\n") + "\n\n")
    }

    public func append(_ text: String) {
        guard !text.isEmpty else { return }
        let data = Data(text.utf8)
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        do {
            try handle.write(contentsOf: data)
        } catch {
            // Logging must never take a game down.
        }
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        try? handle.close()
    }
}

public enum LogStore {
    /// Newest first.
    public static func files(bottleID: String) -> [URL] {
        let directory = AppPaths.logDirectory(bottleID: bottleID)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return files
            .filter { $0.pathExtension == "log" }
            .sorted {
                let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            }
    }

    public static func latest(bottleID: String) -> URL? {
        files(bottleID: bottleID).first
    }

    public static func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    public static func latestText(bottleID: String) -> String {
        guard let url = latest(bottleID: bottleID) else { return "" }
        return (try? read(url)) ?? ""
    }

    /// Last `lines` lines of a log, for terminal output.
    public static func tail(_ url: URL, lines: Int) -> String {
        guard lines > 0, let text = try? read(url) else { return "" }
        var all = text.split(separator: "\n", omittingEmptySubsequences: false)
        if all.last?.isEmpty == true { all.removeLast() }
        return all.suffix(lines).joined(separator: "\n")
    }
}
