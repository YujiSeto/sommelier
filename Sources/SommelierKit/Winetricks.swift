import Foundation

/// Downloads and runs winetricks, the community library of Windows dependency
/// installers (Visual C++ runtimes, .NET, XAudio, XNA, DirectX 9…).
///
/// Winetricks is a single shell script; we pin a release so a recipe cannot
/// suddenly change behaviour between runs.
public final class WinetricksManager {
    public static let pinnedVersion = "20260125"

    public static var scriptURL: URL {
        URL(string: "https://raw.githubusercontent.com/Winetricks/winetricks/\(pinnedVersion)/src/winetricks")!
    }

    public init() {}

    private var versionMarker: URL {
        AppPaths.cache.appendingPathComponent("winetricks.version")
    }

    /// Ensures the pinned script is present and executable, downloading it if needed.
    public func ensureScript(log: ((String) -> Void)? = nil) throws -> URL {
        try AppPaths.ensureDirectories()
        let script = AppPaths.winetricks

        let installedVersion = (try? String(contentsOf: versionMarker, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let size = ((try? FileManager.default.attributesOfItem(atPath: script.path))?[.size] as? Int) ?? 0
        if FileManager.default.fileExists(atPath: script.path),
           installedVersion == Self.pinnedVersion,
           size > 100_000 {
            return script
        }

        log?("Downloading winetricks \(Self.pinnedVersion)…")
        try Downloader.download(from: Self.scriptURL, to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try Self.pinnedVersion.write(to: versionMarker, atomically: true, encoding: .utf8)
        return script
    }

    /// Runs `winetricks -q <verbs>` against a bottle's prefix.
    ///
    /// - Parameter timeout: dependency installers can be slow; default 30 minutes.
    public func run(
        verbs: [String],
        bottle: Bottle,
        runtime: WineRuntime,
        timeout: TimeInterval = 1800,
        log: ((String) -> Void)? = nil
    ) throws -> ProcessResult {
        guard !verbs.isEmpty else {
            return ProcessResult(exitCode: 0, output: "no verbs", timedOut: false, duration: 0)
        }
        let script = try ensureScript(log: log)
        let binary = try runtime.wineBinary()

        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = bottle.prefixURL.path
        env["WINE"] = binary.path
        env["WINEDEBUG"] = "-all"
        env["WINETRICKS_SUPER_QUIET"] = "1"
        let path = [binary.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
            .joined(separator: ":")
        env["PATH"] = path

        let result = try ProcessRunner.run(
            URL(fileURLWithPath: "/bin/bash"),
            arguments: [script.path, "-q"] + verbs,
            environment: env,
            timeout: timeout,
            outputHandler: log
        )
        return result
    }

    /// Tools winetricks uses for a subset of verbs (cabinet extraction, 7z archives).
    public static func missingOptionalTools() -> [String] {
        var missing: [String] = []
        if ProcessRunner.which("cabextract") == nil { missing.append("cabextract") }
        return missing
    }
}
