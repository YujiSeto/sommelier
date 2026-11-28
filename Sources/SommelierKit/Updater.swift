import Foundation

/// The app version. `Bundle.main` wins inside the app; the CLI and tests fall
/// back to this constant. Keep it in sync with `packaging/Info.plist`.
public enum SommelierVersion {
    public static let current = "0.3.0"

    public static var display: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !value.isEmpty {
            return value
        }
        return current
    }
}

/// A GitHub release that ships a Sommelier app zip.
public struct AppRelease: Identifiable, Codable, Sendable {
    public var id: String { version }
    public let version: String
    public let tag: String
    public let name: String
    public let notes: String
    public let pageURL: URL
    public let downloadURL: URL
    public let sha256: String
    public let sizeBytes: Int
    public let publishedAt: Date?

    public var sizeMB: Double { Double(sizeBytes) / 1_000_000 }
}

public enum ReleaseParseError: Error, CustomStringConvertible {
    case noZipAsset
    case missingChecksum
    case invalidChecksum
    case badURL

    public var description: String {
        switch self {
        case .noZipAsset:
            return "The release has no Sommelier .zip asset."
        case .missingChecksum:
            return "The release asset has no SHA-256 digest, so the update cannot be verified."
        case .invalidChecksum:
            return "The release SHA-256 digest is malformed."
        case .badURL:
            return "The release contains an invalid URL."
        }
    }
}

/// Parses `GET /repos/{owner}/{repo}/releases/latest`.
public enum ReleaseParser {
    public static func parse(_ data: Data, checksumOverride: String? = nil) throws -> AppRelease {
        let decoder = JSONDecoder()
        let payload: GitHubReleasePayload
        do {
            payload = try decoder.decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw SommelierError.io("Could not parse the GitHub release: \(error.localizedDescription)")
        }

        let candidates = payload.assets.filter {
            $0.name.lowercased().hasSuffix(".zip")
                && $0.name.lowercased().contains("sommelier")
        }
        guard let asset = candidates.first(where: { $0.name.lowercased().contains("macos-arm64") })
            ?? candidates.first else {
            throw ReleaseParseError.noZipAsset
        }

        let digest = (asset.digest ?? "").lowercased()
        let prefix = "sha256:"
        let sha: String
        if digest.hasPrefix(prefix) {
            sha = String(digest.dropFirst(prefix.count))
        } else if let checksumOverride, checksumOverride.count == 64,
                  checksumOverride.allSatisfy({ $0.isHexDigit }) {
            sha = checksumOverride.lowercased()
        } else {
            throw ReleaseParseError.missingChecksum
        }
        guard sha.count == 64, sha.allSatisfy({ $0.isHexDigit }) else {
            throw ReleaseParseError.invalidChecksum
        }

        guard let downloadURL = URL(string: asset.browser_download_url),
              let pageURL = URL(string: payload.html_url) else {
            throw ReleaseParseError.badURL
        }

        var version = payload.tag_name.trimmingCharacters(in: .whitespacesAndNewlines)
        if version.hasPrefix("v") || version.hasPrefix("V") {
            version.removeFirst()
        }

        return AppRelease(
            version: version,
            tag: payload.tag_name,
            name: payload.name ?? payload.tag_name,
            notes: payload.body ?? "",
            pageURL: pageURL,
            downloadURL: downloadURL,
            sha256: sha,
            sizeBytes: asset.size,
            publishedAt: Self.date(from: payload.published_at)
        )
    }

    /// Locates `SHA256SUMS.txt` and the app zip in a release payload, so the
    /// updater can still verify a release whose asset digest is missing.
    public static func checksumAssets(from data: Data) -> (zipName: String, sumsURL: URL)? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = object["assets"] as? [[String: Any]] else { return nil }
        func name(_ asset: [String: Any]) -> String { asset["name"] as? String ?? "" }
        func url(_ asset: [String: Any]) -> URL? {
            (asset["browser_download_url"] as? String).flatMap(URL.init(string:))
        }
        guard let zip = assets.first(where: {
            name($0).lowercased().hasSuffix(".zip") && name($0).lowercased().contains("sommelier")
        }), let sums = assets.first(where: { name($0) == "SHA256SUMS.txt" }),
           let sumsURL = url(sums) else { return nil }
        return (name(zip), sumsURL)
    }

    /// Extracts the SHA-256 for `fileName` from a sha256sum file.
    public static func sha256(for fileName: String, in sums: Data) -> String? {
        let text = String(decoding: sums, as: UTF8.self)
        for line in text.split(separator: "\n") {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2, let hash = fields.first else { continue }
            let path = String(fields[fields.count - 1])
            if URL(fileURLWithPath: path).lastPathComponent == fileName,
               hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) {
                return hash.lowercased()
            }
        }
        return nil
    }

    static func date(from value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

private struct GitHubReleasePayload: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
        let size: Int
        let digest: String?
    }

    let tag_name: String
    let name: String?
    let body: String?
    let html_url: String
    let published_at: String?
    let assets: [Asset]
}

/// Checks GitHub Releases, downloads the app zip, verifies its SHA-256, and
/// stages it for installation.
public final class Updater {
    public static let defaultRepository = "YujiSeto/sommelier"

    public let repository: String
    public let currentVersion: String
    private let apiBase: URL

    public init(
        repository: String? = nil,
        currentVersion: String? = nil,
        apiBase: URL? = nil
    ) {
        self.repository = repository
            ?? Self.environment("SOMMELIER_UPDATE_REPOSITORY")
            ?? Self.bundleRepository()
            ?? Self.defaultRepository
        self.currentVersion = currentVersion
            ?? Self.environment("SOMMELIER_CURRENT_VERSION")
            ?? SommelierVersion.display
        if let apiBase {
            self.apiBase = apiBase
        } else if let override = Self.environment("SOMMELIER_UPDATE_API"), let url = URL(string: override) {
            self.apiBase = url
        } else {
            self.apiBase = URL(string: "https://api.github.com")!
        }
    }

    /// Returns the release when it is newer than `currentVersion`, otherwise nil.
    public func check() throws -> AppRelease? {
        guard Self.isValidRepository(repository) else {
            throw SommelierError.io("Update repository '\(repository)' is not in owner/name form.")
        }
        let url = apiBase.appendingPathComponent("repos/\(repository)/releases/latest")
        let data = try HTTP.get(url)
        let release: AppRelease
        do {
            release = try ReleaseParser.parse(data)
        } catch ReleaseParseError.missingChecksum {
            // Some uploads have no `digest`; the release checksum file is the fallback.
            guard let assets = ReleaseParser.checksumAssets(from: data),
                  let sums = try? HTTP.get(assets.sumsURL),
                  let sha = ReleaseParser.sha256(for: assets.zipName, in: sums) else {
                throw ReleaseParseError.missingChecksum
            }
            release = try ReleaseParser.parse(data, checksumOverride: sha)
        }
        guard Updater.compareVersions(release.version, currentVersion) == .orderedDescending else {
            return nil
        }
        return release
    }

    /// Downloads the release zip into the updates directory and verifies it.
    @discardableResult
    public func download(
        _ release: AppRelease,
        progress: ((DownloadProgress) -> Void)? = nil
    ) throws -> URL {
        try AppPaths.ensureDirectories()
        let directory = AppPaths.updates.appendingPathComponent(release.version, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let zip = directory.appendingPathComponent("Sommelier-\(release.version).zip")

        if FileManager.default.fileExists(atPath: zip.path),
           (try? Hashing.sha256(ofFileAt: zip)) == release.sha256 {
            return zip
        }

        let partial = zip.appendingPathExtension("part")
        try? FileManager.default.removeItem(at: partial)
        try Downloader.download(from: release.downloadURL, to: partial, progress: progress)

        let digest = try Hashing.sha256(ofFileAt: partial)
        guard digest == release.sha256 else {
            try? FileManager.default.removeItem(at: partial)
            throw SommelierError.checksumMismatch(expected: release.sha256, actual: digest)
        }
        try? FileManager.default.removeItem(at: zip)
        try FileManager.default.moveItem(at: partial, to: zip)
        return zip
    }

    /// Unpacks and validates the app bundle inside a downloaded zip.
    public func stage(zip: URL, release: AppRelease) throws -> URL {
        let directory = zip.deletingLastPathComponent().appendingPathComponent("staged", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let result = try ProcessRunner.run(
            URL(fileURLWithPath: "/usr/bin/ditto"),
            arguments: ["-x", "-k", zip.path, directory.path],
            timeout: 300
        )
        guard result.succeeded else {
            throw SommelierError.extractionFailed(result.output.suffix(1500).description)
        }

        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        guard let app = contents.first(where: { $0.pathExtension == "app" }) else {
            throw SommelierError.extractionFailed("The update zip does not contain a Sommelier.app.")
        }
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == "com.sommelier.app" else {
            throw SommelierError.io("The downloaded app has an unexpected bundle identifier.")
        }
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard version == release.version else {
            throw SommelierError.io("The downloaded app is version \(version ?? "unknown"), expected \(release.version).")
        }
        guard let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw SommelierError.io("The downloaded app has no executable.")
        }
        return app
    }

    /// Semantic-ish comparison: `0.3.0 < 0.3.1 < 0.4`, with prereleases lower
    /// than the final release.
    public static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func parse(_ value: String) -> (numbers: [Int], prerelease: String?) {
            var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
            let pieces = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            let core = String(pieces[0])
            let prerelease = pieces.count > 1 ? String(pieces[1]) : nil
            let numbers = core.split(separator: ".").map { Int($0) ?? 0 }
            return (numbers, prerelease)
        }

        let left = parse(lhs)
        let right = parse(rhs)
        for index in 0..<max(left.numbers.count, right.numbers.count) {
            let a = index < left.numbers.count ? left.numbers[index] : 0
            let b = index < right.numbers.count ? right.numbers[index] : 0
            if a != b { return a < b ? .orderedAscending : .orderedDescending }
        }

        switch (left.prerelease, right.prerelease) {
        case (nil, nil):
            return .orderedSame
        case (nil, _):
            return .orderedDescending
        case (_, nil):
            return .orderedAscending
        case let (a?, b?):
            if a == b { return .orderedSame }
            return a < b ? .orderedAscending : .orderedDescending
        }
    }

    public static func isValidRepository(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    static func bundleRepository() -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SommelierGitHubRepository") as? String,
              !value.isEmpty,
              value != "OWNER/REPO" else { return nil }
        return value
    }

    static func environment(_ key: String) -> String? {
        guard let value = ProcessInfo.processInfo.environment[key], !value.isEmpty else { return nil }
        return value
    }
}

/// Replaces the running app bundle from a staged copy after the app exits.
public enum UpdateInstaller {
    /// Writes the installer script, launches it detached, and returns the script
    /// URL. The caller should terminate the app immediately afterwards.
    @discardableResult
    public static func launch(
        stagedApp: URL,
        replacing targetApp: URL,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws -> URL {
        guard targetApp.pathExtension == "app" else {
            throw SommelierError.io("The current app is not a .app bundle, so it cannot self-update.")
        }
        guard stagedApp.pathExtension == "app" else {
            throw SommelierError.io("The staged update is not a .app bundle.")
        }
        guard !targetApp.path.contains("/AppTranslocation/") else {
            throw SommelierError.io("Sommelier is running from a translocated location. Move it to Applications and try again.")
        }

        let parent = targetApp.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw SommelierError.io("No write access to \(parent.path). Move Sommelier to ~/Applications and try again.")
        }

        try AppPaths.ensureDirectories()
        let script = AppPaths.updates.appendingPathComponent("install-update.sh")
        let log = AppPaths.updates.appendingPathComponent("install.log")
        try scriptText.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, String(pid), targetApp.path, stagedApp.path, log.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return script
    }

    /// The script waits for the app to exit, swaps the bundle, clears quarantine,
    /// re-signs ad-hoc, and relaunches.
    public static let scriptText = """
    #!/bin/bash
    set -u
    PID="$1"
    TARGET="$2"
    STAGED="$3"
    LOG="$4"
    exec >>"$LOG" 2>&1
    echo "=== update $(date) pid=$PID target=$TARGET staged=$STAGED ==="

    while kill -0 "$PID" 2>/dev/null; do
        sleep 0.4
    done

    BACKUP="${TARGET}.old"
    rm -rf "$BACKUP"
    if ! mv "$TARGET" "$BACKUP"; then
        echo "could not move the current app aside"
        exit 1
    fi
    if ! /usr/bin/ditto "$STAGED" "$TARGET"; then
        echo "could not copy the staged app; restoring backup"
        rm -rf "$TARGET"
        mv "$BACKUP" "$TARGET"
        exit 1
    fi

    /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
    /usr/bin/codesign --force --deep --sign - "$TARGET" >/dev/null 2>&1 || true
    if [[ "${SOMMELIER_UPDATE_NO_RELAUNCH:-0}" != "1" ]]; then
        /usr/bin/open "$TARGET"
    fi
    rm -rf "$BACKUP"
    echo "=== update complete ==="
    """
}
