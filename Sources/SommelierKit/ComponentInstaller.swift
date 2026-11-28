import Foundation

/// Installs optional runtime components (currently DXVK) into a bottle's prefix.
public final class ComponentInstaller {
    public init() {}

    /// Files DXVK puts into a prefix; used both for installation and detection.
    public static let dxvkDLLs = ["d3d10core.dll", "d3d11.dll"]

    public func isInstalled(_ component: CatalogComponent, in bottle: Bottle) -> Bool {
        switch component.id {
        case ComponentCatalog.dxvkMacOS.id:
            let system32 = bottle.prefixURL.appendingPathComponent("drive_c/windows/system32")
            return Self.dxvkDLLs.allSatisfy {
                FileManager.default.fileExists(atPath: system32.appendingPathComponent($0).path)
            }
        default:
            return false
        }
    }

    @discardableResult
    public func install(
        _ component: CatalogComponent,
        into bottle: Bottle,
        progress: ((Double, String) -> Void)? = nil,
        log: ((String) -> Void)? = nil
    ) throws -> [String] {
        let system32 = bottle.prefixURL.appendingPathComponent("drive_c/windows/system32")
        guard FileManager.default.fileExists(atPath: system32.path) else {
            throw SommelierError.io("This bottle has no Windows prefix yet. Launch it once, then install \(component.displayName).")
        }

        try AppPaths.ensureDirectories()
        let archive = AppPaths.cache.appendingPathComponent("\(component.id).tar.gz")
        var needsDownload = true
        if FileManager.default.fileExists(atPath: archive.path),
           (try? Hashing.sha256(ofFileAt: archive)) == component.sha256 {
            needsDownload = false
        }
        if needsDownload {
            let partial = archive.appendingPathExtension("part")
            try? FileManager.default.removeItem(at: partial)
            progress?(0.05, "Downloading \(component.displayName)")
            try Downloader.download(from: component.url, to: partial) { update in
                if let fraction = update.fraction {
                    progress?(0.05 + fraction * 0.55, "Downloading \(component.displayName)")
                }
            }
            progress?(0.62, "Verifying checksum")
            let digest = try Hashing.sha256(ofFileAt: partial)
            guard digest == component.sha256 else {
                try? FileManager.default.removeItem(at: partial)
                throw SommelierError.checksumMismatch(expected: component.sha256, actual: digest)
            }
            try? FileManager.default.removeItem(at: archive)
            try FileManager.default.moveItem(at: partial, to: archive)
        }

        progress?(0.7, "Unpacking \(component.displayName)")
        let staging = AppPaths.cache.appendingPathComponent(".staging-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.removeItem(at: staging)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let result = try ProcessRunner.run(
            URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: ["-xzf", archive.path, "-C", staging.path],
            timeout: 300
        )
        guard result.succeeded else {
            throw SommelierError.extractionFailed(result.output.suffix(1500).description)
        }

        guard let directory64 = Self.findDirectory(named: ["x86_64-windows", "x64"], under: staging) else {
            throw SommelierError.extractionFailed("\(component.displayName) archive has no 64-bit DLL directory")
        }

        var installed: [String] = []
        let files = try FileManager.default.contentsOfDirectory(at: directory64, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension.lowercased() == "dll" {
            let destination = system32.appendingPathComponent(file.lastPathComponent)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: file, to: destination)
            installed.append(file.lastPathComponent)
            log?("Installed \(file.lastPathComponent) into the prefix.")
        }

        // 32-bit games use syswow64. Not every component ships 32-bit DLLs.
        if let directory32 = Self.findDirectory(named: ["i386-windows", "x32"], under: staging) {
            let syswow64 = bottle.prefixURL.appendingPathComponent("drive_c/windows/syswow64")
            if FileManager.default.fileExists(atPath: syswow64.path) {
                let files32 = try FileManager.default.contentsOfDirectory(at: directory32, includingPropertiesForKeys: nil)
                for file in files32 where file.pathExtension.lowercased() == "dll" {
                    let destination = syswow64.appendingPathComponent(file.lastPathComponent)
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.copyItem(at: file, to: destination)
                }
            }
        }

        guard !installed.isEmpty else {
            throw SommelierError.extractionFailed("no DLLs found in \(component.displayName) archive")
        }
        progress?(1.0, "Installed \(component.displayName)")
        return installed
    }

    static func findDirectory(named names: [String], under root: URL) -> URL? {
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        while let item = enumerator?.nextObject() as? URL {
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory, names.contains(item.lastPathComponent) {
                return item
            }
        }
        return nil
    }
}
