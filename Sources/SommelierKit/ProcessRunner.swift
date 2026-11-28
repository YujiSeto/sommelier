import Foundation

/// Result of a short-lived child process.
public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let output: String
    public let timedOut: Bool
    public let duration: TimeInterval

    public var succeeded: Bool { exitCode == 0 && !timedOut }

    public init(exitCode: Int32, output: String, timedOut: Bool, duration: TimeInterval) {
        self.exitCode = exitCode
        self.output = output
        self.timedOut = timedOut
        self.duration = duration
    }
}

/// A long-running child process whose output is streamed to a handler.
///
/// Used to launch games: the caller keeps the handle, gets live log lines, and can
/// terminate the game (which also lets Wine's `wineserver` clean up the bottle).
public final class RunningProcess: @unchecked Sendable {
    public let process: Process
    private let pipe: Pipe
    private let accumulator: OutputAccumulator
    private let exitCallbacks = Locked<[(Int32) -> Void]>([])
    private let isFinished = Locked(false)

    fileprivate init(process: Process, pipe: Pipe, accumulator: OutputAccumulator) {
        self.process = process
        self.pipe = pipe
        self.accumulator = accumulator
    }

    public var isRunning: Bool { process.isRunning }
    public var pid: Int32 { process.processIdentifier }
    public var output: String { accumulator.text }

    /// Called on an arbitrary queue when the process exits.
    ///
    /// If the process has already exited the callback fires immediately, which
    /// matters for games that quit before the UI can attach its observer.
    public func onExit(_ callback: @escaping (Int32) -> Void) {
        let alreadyFinished = isFinished.withLock { $0 }
        if alreadyFinished {
            callback(process.terminationStatus)
            return
        }
        exitCallbacks.withLock { $0.append(callback) }
        if isFinished.withLock({ $0 }) {
            callback(process.terminationStatus)
        }
    }

    /// Sends SIGTERM. Games that ignore it are killed after a grace period.
    public func terminate() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
            if self.process.isRunning {
                kill(pid, SIGKILL)
            }
        }
    }

    /// Blocks until the process exits and returns its status.
    @discardableResult
    public func wait() -> Int32 {
        process.waitUntilExit()
        finish()
        return process.terminationStatus
    }

    private let finished = Locked(false)

    private func finish() {
        let alreadyFinished = finished.withLock { value -> Bool in
            if value { return true }
            value = true
            return false
        }
        guard !alreadyFinished else { return }
        isFinished.withLock { $0 = true }
        pipe.fileHandleForReading.readabilityHandler = nil
        accumulator.append(pipe.fileHandleForReading.readDataToEndOfFile())
        let status = process.terminationStatus
        for callback in exitCallbacks.withLock({ $0 }) {
            callback(status)
        }
    }

    fileprivate func started() {
        // `waitUntilExit` is only safe to call once; use the termination handler for cleanup.
        process.terminationHandler = { [weak self] _ in
            self?.finish()
        }
        if !process.isRunning {
            finish()
        }
    }
}

/// Serializes access to a small piece of mutable state.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) {
        self.value = value
    }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

/// Thread-safe text accumulator for process output.
final class OutputAccumulator: @unchecked Sendable {
    private var buffer = Data()
    private let lock = NSLock()
    private let handler: ((String) -> Void)?

    init(handler: ((String) -> Void)?) {
        self.handler = handler
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        let text = String(decoding: data, as: UTF8.self)
        lock.lock()
        buffer.append(data)
        lock.unlock()
        handler?(text)
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: buffer, as: UTF8.self)
    }
}

public enum ProcessRunner {
    /// Runs a command to completion, merging stdout and stderr.
    ///
    /// - Parameter timeout: seconds after which the process is terminated (and
    ///   killed five seconds later if it ignores SIGTERM).
    public static func run(
        _ executable: URL,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil,
        timeout: TimeInterval? = nil,
        outputHandler: ((String) -> Void)? = nil
    ) throws -> ProcessResult {
        let startedAt = Date()
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        process.standardInput = FileHandle.nullDevice

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let accumulator = OutputAccumulator(handler: outputHandler)
        let timedOut = Locked(false)

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                accumulator.append(data)
            }
        }

        do {
            try process.run()
        } catch {
            throw SommelierError.commandFailed(
                executable: executable.lastPathComponent,
                exitCode: -1,
                output: error.localizedDescription
            )
        }

        if let timeout {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { [process] in
                guard process.isRunning else { return }
                timedOut.withLock { $0 = true }
                process.terminate()
                let pid = process.processIdentifier
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
                    if process.isRunning { kill(pid, SIGKILL) }
                }
            }
        }

        process.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        accumulator.append(pipe.fileHandleForReading.readDataToEndOfFile())

        return ProcessResult(
            exitCode: process.terminationStatus,
            output: accumulator.text,
            timedOut: timedOut.withLock { $0 },
            duration: Date().timeIntervalSince(startedAt)
        )
    }

    /// Starts a long-running process (a game) with streamed, merged output.
    public static func start(
        _ executable: URL,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil,
        outputHandler: ((String) -> Void)? = nil
    ) throws -> RunningProcess {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        process.standardInput = FileHandle.nullDevice

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let accumulator = OutputAccumulator(handler: outputHandler)
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                accumulator.append(data)
            }
        }

        do {
            try process.run()
        } catch {
            throw SommelierError.commandFailed(
                executable: executable.lastPathComponent,
                exitCode: -1,
                output: error.localizedDescription
            )
        }

        let running = RunningProcess(process: process, pipe: pipe, accumulator: accumulator)
        running.started()
        return running
    }

    /// Locates an executable in `PATH`.
    public static func which(_ name: String) -> URL? {
        guard let path = ProcessInfo.processInfo.environment["PATH"] else { return nil }
        for directory in path.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        // PATH can be minimal when launched from Finder.
        for directory in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"] {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    /// A copy of the current environment with `overrides` applied.
    public static func environment(overrides: [String: String]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (key, value) in overrides { env[key] = value }
        return env
    }
}
