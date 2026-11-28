import Foundation

/// Progress for the optional Metal graphics engine (patched Wine 10 + DXMT).
public struct GraphicsEngineProgress: Sendable {
    public enum Phase: String, Sendable {
        case downloading
        case extracting
        case finishing
    }

    public var phase: Phase
    public var message: String
    public var fraction: Double?

    public init(phase: Phase, message: String, fraction: Double? = nil) {
        self.phase = phase
        self.message = message
        self.fraction = fraction
    }
}

/// Installs the pinned Wine 10 + DXMT engine used by Unity 6 / Direct3D 11.1
/// games. The same engine is what Highball ships; every component is fetched
/// from its upstream release and checked against a pinned SHA-256.
///
/// Layout under `runtimes/highball-r30`:
///   engine/                 patched Wine (bin/wine, lib/wine/...)
///   frameworks/             GStreamer, MoltenVK, audio helpers
///   renderers/dxmt/wine/    DXMT overlay (x86_64/i386 Windows + winemetal.so)
///   renderers/d9vk-modern/  DXVK's Direct3D 9 beside DXMT
///   runtime.json            Sommelier runtime record
public final class GraphicsEngineManager {
    public static let engineID = "highball-r30"
    public static let displayName = "Metal Engine (DXMT)"
    public static let engineVersion = "10.0"
    public static let componentsURL = URL(string: "https://github.com/gauthierpiarrette/highball-engine/releases")!

    private let fileManager = FileManager.default

    public init() {}

    public var installRoot: URL {
        AppPaths.runtimes.appendingPathComponent(Self.engineID, isDirectory: true)
    }

    public var engineRoot: URL {
        installRoot.appendingPathComponent("engine", isDirectory: true)
    }

    public func isInstalled() -> Bool {
        fileManager.fileExists(atPath: engineRoot.appendingPathComponent("bin/wine").path)
            && fileManager.fileExists(atPath: installRoot.appendingPathComponent("renderers/dxmt/wine/x86_64-windows/d3d11.dll").path)
            && fileManager.fileExists(atPath: installRoot.appendingPathComponent("runtime.json").path)
    }

    public func installedRuntime() -> WineRuntime? {
        guard isInstalled() else { return nil }
        return try? JSONCoding.read(WineRuntime.self, from: installRoot.appendingPathComponent("runtime.json"))
    }

    @discardableResult
    public func install(
        progress: ((GraphicsEngineProgress) -> Void)? = nil,
        log: ((String) -> Void)? = nil
    ) throws -> WineRuntime {
        try AppPaths.ensureDirectories()

        if isInstalled(), let runtime = installedRuntime() {
            log?("Metal engine is already installed.")
            return runtime
        }

        let cache = AppPaths.cache.appendingPathComponent("graphics-engine-r30", isDirectory: true)
        try fileManager.createDirectory(at: cache, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: installRoot.path) {
            try? fileManager.removeItem(at: installRoot)
        }
        try fileManager.createDirectory(at: installRoot, withIntermediateDirectories: true)

        let components = Self.components
        for (index, component) in components.enumerated() {
            log?("Metal engine: \(component.name) \(component.sourceDescription)")
            let archive = try download(component, cache: cache, index: index, total: components.count, progress: progress)
            try extract(component, archive: archive, progress: progress, index: index, total: components.count, log: log)
        }

        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engineRoot.appendingPathComponent("bin/wine").path)
        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engineRoot.appendingPathComponent("bin/wineserver").path)
        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engineRoot.appendingPathComponent("bin/wine64").path)

        let runtime = WineRuntime(
            id: Self.engineID,
            displayName: Self.displayName,
            version: Self.engineVersion,
            kind: .custom,
            arch: .x86_64,
            installPath: engineRoot.path,
            sourceURL: Self.componentsURL.absoluteString,
            notes: "Wine 10.0 (Sikarugir) + DXMT r30. Needed by Unity 6/Direct3D 11.1 games such as R.E.P.O."
        )
        try JSONCoding.write(runtime, to: installRoot.appendingPathComponent("runtime.json"))

        // Remove the quarantine flag from downloaded/extracted binaries; the
        // app is ad-hoc signed and users launch it from Finder.
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", installRoot.path]
        try? xattr.run()
        xattr.waitUntilExit()

        guard isInstalled() else {
            throw SommelierError.io("The Metal engine was extracted but its files are incomplete. Try installing it again.")
        }

        progress?(GraphicsEngineProgress(phase: .finishing, message: "Metal engine ready", fraction: 1))
        log?("Metal engine installed at \(installRoot.path).")
        return runtime
    }

    // MARK: - Components

    private enum Archive {
        case xz
        case gz

        var flag: String { self == .xz ? "-xJf" : "-xzf" }
    }

    private enum Source {
        /// Move the children of a directory inside the archive.
        case children(String, String)
        /// Copy a single file from the archive.
        case file(String, String)
    }

    private struct Component {
        var name: String
        var filename: String
        var url: String
        var sha256: String
        var archive: Archive
        var source: Source

        var sourceDescription: String {
            switch source {
            case let .children(path, _): return "(\(path))"
            case let .file(path, _): return "(\(path))"
            }
        }
    }

    private static let components: [Component] = [
        Component(
            name: "Wine 10.0", filename: "wine.tar.xz",
            url: "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir10.0_6.tar.xz",
            sha256: "9da7ee0cbf386522f3a9906943726d9c3c125dbbd9ab120e3cde80e88d6091b2",
            archive: .xz, source: .children("wswine.bundle", "engine")
        ),
        Component(
            name: "Wine frameworks", filename: "runtime.tar.xz",
            url: "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.11.tar.xz",
            sha256: "9fa15479e7ff6abd99c1d07be285fb95f41fc6991586502427152b1f7d6ccb8a",
            archive: .xz, source: .children("Template-1.0.11.app/Contents/Frameworks", "frameworks")
        ),
        Component(
            name: "DXMT", filename: "dxmt.tar.gz",
            url: "https://github.com/gauthierpiarrette/highball-engine/releases/download/dxmt-highball-20261017T231707Z-331c552/dxmt-highball-20261017T231707Z-331c552.tar.gz",
            sha256: "89e731b81cc1ef741accb2e707159f121ed822a083f14f16da445cd8dbbf4703",
            archive: .gz, source: .children("highball", "renderers/dxmt/wine")
        ),
        Component(
            name: "MoltenVK", filename: "moltenvk.tar.gz",
            url: "https://github.com/gauthierpiarrette/highball/releases/download/engine-components/moltenvk-1.4.1-shadow-import-1-shadow-readback-1-x86_64.tar.gz",
            sha256: "4ad96a8ea08e0d3a6def2bfb6e0c427b2ce20a4109a0cb431f14957f7a721779",
            archive: .gz, source: .file("libMoltenVK.dylib", "frameworks/libMoltenVK.dylib")
        ),
        Component(
            name: "Direct3D 9", filename: "d9vk.tar.xz",
            url: "https://github.com/gauthierpiarrette/highball-engine/releases/download/d9vk-dxvk-macos-3.1-20260916/d9vk-dxvk-macos-3.1-20260916.tar.xz",
            sha256: "0fabdffde07ef1ef041e95181ca1507db96919cf70acfa91a15c159718ad7611",
            archive: .xz, source: .children("renderers/d9vk/wine", "renderers/d9vk-modern/wine")
        ),
        Component(
            name: "Window driver patch", filename: "winemac.tar.xz",
            url: "https://github.com/gauthierpiarrette/highball-engine/releases/download/winemac-focus-20261006/winemac-focus-20261006.tar.xz",
            sha256: "5bf89e7c5c1309d2e4d53c40d70ef98bba33b7d9dbff4e0976524ac537949f08",
            archive: .xz, source: .file("winemac.so", "engine/lib/wine/x86_64-unix/winemac.so")
        ),
        Component(
            name: "Wine server patch", filename: "deps.tar.xz",
            url: "https://github.com/gauthierpiarrette/highball-engine/releases/download/wine10-dep-20261003/wine10-dep-20261003.tar.xz",
            sha256: "be0a6de062b21b111c38aaaded76160c75ba3c167f7f6740b31cff3b8902a298",
            archive: .xz, source: .file("wineserver", "engine/bin/wineserver")
        ),
        Component(
            name: "Wine loader patch", filename: "deps.tar.xz",
            url: "https://github.com/gauthierpiarrette/highball-engine/releases/download/wine10-dep-20261003/wine10-dep-20261003.tar.xz",
            sha256: "be0a6de062b21b111c38aaaded76160c75ba3c167f7f6740b31cff3b8902a298",
            archive: .xz, source: .file("ntdll.so", "engine/lib/wine/x86_64-unix/ntdll.so")
        ),
        Component(
            name: "Audio buffer", filename: "audiobuf.tar.xz",
            url: "https://github.com/gauthierpiarrette/highball-engine/releases/download/audiobuf-20261103/audiobuf-20261103.tar.xz",
            sha256: "617b8feb3651227c9c27419e4dc58835e8ca471ef7ce3b13b0ddaea7c067454f",
            archive: .xz, source: .file("libhbaudiobuf.dylib", "frameworks/libhbaudiobuf.dylib")
        ),
    ]

    // MARK: - Download / extract

    private func download(
        _ component: Component,
        cache: URL,
        index: Int,
        total: Int,
        progress: ((GraphicsEngineProgress) -> Void)?
    ) throws -> URL {
        let destination = cache.appendingPathComponent(component.filename)
        if fileManager.fileExists(atPath: destination.path),
           (try? Hashing.sha256(ofFileAt: destination)) == component.sha256 {
            return destination
        }
        try? fileManager.removeItem(at: destination)
        progress?(GraphicsEngineProgress(
            phase: .downloading,
            message: "Downloading \(component.name)…",
            fraction: Double(index) / Double(total)
        ))
        try Downloader.download(from: URL(string: component.url)!, to: destination) { update in
            let inner = update.fraction ?? 0
            progress?(GraphicsEngineProgress(
                phase: .downloading,
                message: "Downloading \(component.name)…",
                fraction: (Double(index) + inner) / Double(total)
            ))
        }
        let digest = try Hashing.sha256(ofFileAt: destination)
        guard digest == component.sha256 else {
            try? fileManager.removeItem(at: destination)
            throw SommelierError.io("Metal engine download failed its checksum (\(component.name)). Try again.")
        }
        return destination
    }

    private func extract(
        _ component: Component,
        archive: URL,
        progress: ((GraphicsEngineProgress) -> Void)?,
        index: Int,
        total: Int,
        log: ((String) -> Void)?
    ) throws {
        progress?(GraphicsEngineProgress(
            phase: .extracting,
            message: "Extracting \(component.name)…",
            fraction: Double(index) / Double(total)
        ))

        let temp = installRoot.appendingPathComponent(".extract-\(index)", isDirectory: true)
        try? fileManager.removeItem(at: temp)
        try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temp) }

        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = [component.archive.flag, archive.path, "-C", temp.path]
        let err = Pipe()
        tar.standardError = err
        try tar.run()
        tar.waitUntilExit()
        guard tar.terminationStatus == 0 else {
            let text = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw SommelierError.io("Could not extract \(component.name): \(text.suffix(300))")
        }

        switch component.source {
        case let .children(path, destination):
            let source = temp.appendingPathComponent(path, isDirectory: true)
            let target = installRoot.appendingPathComponent(destination, isDirectory: true)
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            let children = try fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            for child in children {
                let destinationURL = target.appendingPathComponent(child.lastPathComponent)
                try? fileManager.removeItem(at: destinationURL)
                try fileManager.moveItem(at: child, to: destinationURL)
            }
        case let .file(path, destination):
            let source = temp.appendingPathComponent(path)
            let target = installRoot.appendingPathComponent(destination)
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fileManager.removeItem(at: target)
            try fileManager.copyItem(at: source, to: target)
        }
        log?("  \(component.name) placed.")
    }
}
