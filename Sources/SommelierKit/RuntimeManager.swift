import Foundation

public enum HTTP {
    /// Small synchronous GET used for release metadata.
    public static func get(_ url: URL, timeout: TimeInterval = 30) throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Sommelier/0.1 (macOS)", forHTTPHeaderField: "User-Agent")

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let semaphore = DispatchSemaphore(value: 0)
        let box = Locked<Result<Data, Error>?>(nil)
        session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                box.withLock { $0 = .failure(error) }
                return
            }
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                box.withLock { $0 = .failure(SommelierError.downloadFailed("HTTP \(http.statusCode) for \(url.absoluteString)")) }
                return
            }
            box.withLock { $0 = .success(data ?? Data()) }
        }.resume()

        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            throw SommelierError.downloadFailed("request timed out: \(url.absoluteString)")
        }
        guard let result = box.withLock({ $0 }) else {
            throw SommelierError.downloadFailed("no response for \(url.absoluteString)")
        }
        return try result.get()
    }
}

struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String
        let size: Int
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
            case digest
        }
    }

    let tagName: String
    let publishedAt: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case publishedAt = "published_at"
        case assets
    }
}

public extension RuntimeCatalog {
    /// Resolves the newest Gcenx `wine-devel` build from GitHub.
    ///
    /// The release API publishes a `sha256:` digest per asset, so even a
    /// dynamically resolved build is verified before it is unpacked.
    static func fetchLatestWine() throws -> CatalogRuntime {
        let url = URL(string: "https://api.github.com/repos/Gcenx/macOS_Wine_builds/releases/latest")!
        let data = try HTTP.get(url)
        let release: GitHubRelease
        do {
            release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw SommelierError.downloadFailed("could not parse the GitHub release: \(error.localizedDescription)")
        }

        guard let asset = release.assets.first(where: {
            $0.name.contains("wine-devel") && $0.name.hasSuffix(".tar.xz")
        }) else {
            throw SommelierError.runtimeNotFound("no wine-devel asset in release \(release.tagName)")
        }

        let digest = (asset.digest ?? "").replacingOccurrences(of: "sha256:", with: "")
        return CatalogRuntime(
            id: "gcenx-wine-devel-\(release.tagName)",
            displayName: "Wine \(release.tagName) (devel)",
            version: release.tagName,
            kind: .wine,
            arch: .x86_64,
            url: URL(string: asset.browserDownloadURL)!,
            sha256: digest,
            sizeBytes: asset.size,
            summary: "Latest free Wine development build from Gcenx. Needs Rosetta 2 on Apple Silicon.",
            license: "LGPL-2.1-or-later"
        )
    }
}

/// Installs, removes and discovers Wine runtimes.
public final class RuntimeManager {
    public init() {}

    public func installed() -> [WineRuntime] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: AppPaths.runtimes,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var runtimes: [WineRuntime] = []
        for directory in contents where directory.pathExtension != "app" {
            let metadata = directory.appendingPathComponent("runtime.json")
            guard FileManager.default.fileExists(atPath: metadata.path) else { continue }
            if let runtime = try? JSONCoding.read(WineRuntime.self, from: metadata) {
                runtimes.append(runtime)
            }
        }
        return runtimes.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    public func runtime(id: String) -> WineRuntime? {
        installed().first { $0.id == id }
    }

    /// First installed runtime, preferring the newest Wine development build.
    public func defaultRuntime() -> WineRuntime? {
        installed().sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind == .wine }
            return lhs.version.compare(rhs.version, options: .numeric) == .orderedDescending
        }.first
    }

    public func requireRuntime(_ id: String) throws -> WineRuntime {
        guard let runtime = runtime(id: id) else {
            throw SommelierError.runtimeNotInstalled(id)
        }
        return runtime
    }

    public struct InstallProgress: Sendable {
        public enum Phase: String, Sendable {
            case downloading
            case verifying
            case extracting
            case finishing
        }

        public var phase: Phase
        public var message: String
        public var download: DownloadProgress?

        public init(phase: Phase, message: String, download: DownloadProgress? = nil) {
            self.phase = phase
            self.message = message
            self.download = download
        }
    }

    @discardableResult
    public func install(
        _ catalog: CatalogRuntime,
        progress: ((InstallProgress) -> Void)? = nil,
        log: ((String) -> Void)? = nil
    ) throws -> WineRuntime {
        try AppPaths.ensureDirectories()

        if let existing = runtime(id: catalog.id) {
            log?("Runtime \(catalog.id) is already installed.")
            return existing
        }

        let archive = AppPaths.cache.appendingPathComponent("\(catalog.id).tar.xz")
        let needsDownload: Bool
        if FileManager.default.fileExists(atPath: archive.path),
           (try? Hashing.sha256(ofFileAt: archive)) == catalog.sha256 {
            needsDownload = false
        } else {
            needsDownload = true
        }

        if needsDownload {
            let partial = archive.appendingPathExtension("part")
            try? FileManager.default.removeItem(at: partial)
            progress?(InstallProgress(
                phase: .downloading,
                message: "Downloading \(catalog.displayName) (\(catalog.sizeMB) MB)"
            ))
            try Downloader.download(from: catalog.url, to: partial) { download in
                progress?(InstallProgress(
                    phase: .downloading,
                    message: "Downloading \(catalog.displayName)",
                    download: download
                ))
            }

            progress?(InstallProgress(phase: .verifying, message: "Verifying SHA-256"))
            let digest = try Hashing.sha256(ofFileAt: partial)
            guard digest == catalog.sha256 else {
                try? FileManager.default.removeItem(at: partial)
                throw SommelierError.checksumMismatch(expected: catalog.sha256, actual: digest)
            }
            try? FileManager.default.removeItem(at: archive)
            try FileManager.default.moveItem(at: partial, to: archive)
        }

        if !catalog.sha256.isEmpty {
            let digest = try Hashing.sha256(ofFileAt: archive)
            guard digest == catalog.sha256 else {
                try? FileManager.default.removeItem(at: archive)
                throw SommelierError.checksumMismatch(expected: catalog.sha256, actual: digest)
            }
        }

        progress?(InstallProgress(phase: .extracting, message: "Unpacking \(catalog.displayName)"))
        let staging = AppPaths.runtimes.appendingPathComponent(".staging-\(UUID().uuidString.prefix(8))")
        let finalRoot = AppPaths.runtimeDirectory(id: catalog.id)
        try? FileManager.default.removeItem(at: finalRoot)
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            let result = try ProcessRunner.run(
                URL(fileURLWithPath: "/usr/bin/tar"),
                arguments: ["-xJf", archive.path, "-C", staging.path],
                timeout: 900
            )
            guard result.succeeded else {
                throw SommelierError.extractionFailed(result.output.suffix(2000).description)
            }

            try FileManager.default.createDirectory(at: finalRoot, withIntermediateDirectories: true)
            let entries = try FileManager.default.contentsOfDirectory(
                at: staging,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            let appBundles = entries.filter { $0.pathExtension == "app" }
            var installPath = finalRoot

            if entries.count == 1, let app = appBundles.first {
                let destination = finalRoot.appendingPathComponent(app.lastPathComponent)
                try FileManager.default.moveItem(at: app, to: destination)
                installPath = destination
            } else {
                for entry in entries {
                    try FileManager.default.moveItem(at: entry, to: finalRoot.appendingPathComponent(entry.lastPathComponent))
                }
            }
            try? FileManager.default.removeItem(at: staging)

            var runtime = WineRuntime(
                id: catalog.id,
                displayName: catalog.displayName,
                version: catalog.version,
                kind: catalog.kind,
                arch: catalog.arch,
                installPath: installPath.path,
                sourceURL: catalog.url.absoluteString
            )

            guard let binary = try? runtime.wineBinary() else {
                throw SommelierError.extractionFailed("unpacked runtime does not contain a Wine loader")
            }

            // Report the exact version the loader reports, if it can run at all.
            if let versionCheck = try? ProcessRunner.run(binary, arguments: ["--version"], timeout: 60),
               versionCheck.succeeded {
                let reported = versionCheck.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if !reported.isEmpty { runtime.version = reported }
            } else {
                runtime.notes = "The loader could not run. On Apple Silicon this usually means Rosetta 2 is missing."
            }

            try JSONCoding.write(runtime, to: finalRoot.appendingPathComponent("runtime.json"))
            progress?(InstallProgress(phase: .finishing, message: "Installed \(runtime.displayName)"))
            log?("Installed \(runtime.displayName) at \(installPath.path)")
            return runtime
        } catch {
            try? FileManager.default.removeItem(at: staging)
            try? FileManager.default.removeItem(at: finalRoot)
            if let sommelier = error as? SommelierError { throw sommelier }
            throw SommelierError.extractionFailed(error.localizedDescription)
        }
    }

    public func remove(id: String) throws {
        let directory = AppPaths.runtimeDirectory(id: id)
        guard FileManager.default.fileExists(atPath: directory.path) else {
            throw SommelierError.runtimeNotInstalled(id)
        }
        try FileManager.default.removeItem(at: directory)
    }

    /// Registers a Wine installation the user already has (GPTK, CrossOver, Whisky…).
    public func addLocal(name: String, path: URL, kind: RuntimeKind = .custom, arch: RuntimeArch? = nil) throws -> WineRuntime {
        try AppPaths.ensureDirectories()
        let resolvedPath = path
        let probe = WineRuntime(
            id: "probe",
            displayName: name,
            version: "unknown",
            kind: kind,
            arch: arch ?? .x86_64,
            installPath: resolvedPath.path
        )
        let binary = try probe.wineBinary()

        let baseID = "\(kind.rawValue)-\(name.slugified)"
        var id = baseID
        var counter = 2
        while FileManager.default.fileExists(atPath: AppPaths.runtimeDirectory(id: id).path) {
            id = "\(baseID)-\(counter)"
            counter += 1
        }

        var version = "unknown"
        if let result = try? ProcessRunner.run(binary, arguments: ["--version"], timeout: 60), result.succeeded {
            version = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let runtime = WineRuntime(
            id: id,
            displayName: name,
            version: version,
            kind: kind,
            arch: arch ?? ArchDetector.ofExecutable(binary),
            installPath: resolvedPath.path,
            notes: "Registered from a local installation."
        )
        try JSONCoding.write(runtime, to: AppPaths.runtimeDirectory(id: id).appendingPathComponent("runtime.json"))
        return runtime
    }
}

public enum ArchDetector {
    /// Reads the Mach-O architecture of an executable using `file`.
    public static func ofExecutable(_ url: URL) -> RuntimeArch {
        guard let result = try? ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/file"), arguments: ["-b", url.path], timeout: 10),
              result.succeeded else { return .x86_64 }
        let output = result.output
        if output.contains("arm64") && !output.contains("x86_64") { return .arm64 }
        return .x86_64
    }
}
