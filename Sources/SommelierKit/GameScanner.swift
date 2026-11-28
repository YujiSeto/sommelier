import Foundation

/// A game Sommelier found on disk but has not turned into a bottle yet.
public struct ScannedGame: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var source: GameSource
    public var appID: String?
    public var installDirectory: String
    public var executables: [String]
    /// Set when the Steam install also contains a native macOS build.
    public var nativeMacBundle: String?

    public var primaryExecutable: String? { executables.first }
    public var hasNativeMacVersion: Bool { nativeMacBundle != nil }
}

/// Finds installed games, starting with the Steam library.
///
/// Sommelier deliberately does not download games: it points Wine at copies the
/// user already owns. Steam's own client is not modified.
public final class GameScanner {
    public init() {}

    public func scanAll() -> [ScannedGame] {
        var games = scanSteam()
        let seen = Set(games.map(\.id))
        for directory in [NSHomeDirectory() + "/Games", NSHomeDirectory() + "/Documents/Games"] {
            let url = URL(fileURLWithPath: directory, isDirectory: true)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            for game in scanDirectory(url) where !seen.contains(game.id) {
                games.append(game)
            }
        }
        return games.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func scanSteam() -> [ScannedGame] {
        let steamRoot = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/Steam", isDirectory: true)
        let defaultSteamApps = steamRoot.appendingPathComponent("steamapps", isDirectory: true)

        var libraries: [URL] = [defaultSteamApps]
        let vdf = steamRoot.appendingPathComponent("steamapps/libraryfolders.vdf")
        if let text = try? String(contentsOf: vdf, encoding: .utf8) {
            for path in VDF.values(for: "path", in: text) {
                let apps = URL(fileURLWithPath: path, isDirectory: true)
                    .appendingPathComponent("steamapps", isDirectory: true)
                if !libraries.contains(apps) { libraries.append(apps) }
            }
        }

        var games: [ScannedGame] = []
        for steamapps in libraries {
            let manifests = (try? FileManager.default.contentsOfDirectory(
                at: steamapps,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            for manifest in manifests
            where manifest.lastPathComponent.hasPrefix("appmanifest_") && manifest.pathExtension == "acf" {
                guard let text = try? String(contentsOf: manifest, encoding: .utf8) else { continue }
                let fields = VDF.pairs(in: text)
                guard let appID = fields["appid"], let name = fields["name"], let installDir = fields["installdir"] else {
                    continue
                }
                let directory = steamapps.appendingPathComponent("common/\(installDir)", isDirectory: true)
                guard FileManager.default.fileExists(atPath: directory.path) else { continue }

                let native = Self.firstAppBundle(in: directory)
                let executables = Self.executables(in: directory, preferredName: name)
                guard !executables.isEmpty || native != nil else { continue }

                games.append(ScannedGame(
                    id: "steam:\(appID)",
                    name: name,
                    source: .steam,
                    appID: appID,
                    installDirectory: directory.path,
                    executables: executables.map(\.path),
                    nativeMacBundle: native?.path
                ))
            }
        }
        return games
    }

    /// Scans an arbitrary folder for Windows executables.
    public func scanDirectory(_ directory: URL) -> [ScannedGame] {
        let executables = Self.executables(in: directory, preferredName: directory.lastPathComponent)
        guard !executables.isEmpty else { return [] }
        return [ScannedGame(
            id: "manual:\(directory.lastPathComponent.slugified)",
            name: directory.lastPathComponent,
            source: .manual,
            appID: nil,
            installDirectory: directory.path,
            executables: executables.map(\.path),
            nativeMacBundle: nil
        )]
    }

    /// Ranked Windows executables under a game directory.
    public static func executables(in directory: URL, preferredName: String?) -> [URL] {
        let skippedDirectories = Set([
            "redist", "redistributables", "_commonredist", "directx", "dotnet", "vcredist",
            "support", "installers", "dxsetup", "tools", "crashpad",
        ])
        let skippedNames = [
            "unins", "uninstall", "vc_redist", "vcredist", "dxsetup", "dxwebsetup",
            "dotnet", "unitycrashhandler", "crashpad_handler", "installer", "setup",
        ]
        let normalizedGame = (preferredName ?? "").lowercased()

        var found: [(url: URL, score: Int)] = []
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var visited = 0
        while let item = enumerator.nextObject() as? URL {
            visited += 1
            if visited > 20_000 { break }
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                if skippedDirectories.contains(item.lastPathComponent.lowercased()) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard item.pathExtension.lowercased() == "exe" else { continue }

            let name = item.lastPathComponent.lowercased()
            if skippedNames.contains(where: { name.contains($0) }) { continue }

            var score = 0
            let stem = item.deletingPathExtension().lastPathComponent.lowercased()
            if !normalizedGame.isEmpty, stem.contains(normalizedGame) || normalizedGame.contains(stem) {
                score += 100
            }
            let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > 2_000_000 { score += 20 }
            if size > 20_000_000 { score += 20 }
            if name.contains("launcher") { score -= 15 }
            let depth = item.pathComponents.count - directory.pathComponents.count
            score -= depth * 5
            found.append((item, score))
        }

        return found
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
            }
            .prefix(25)
            .map(\.url)
    }

    static func firstAppBundle(in directory: URL) -> URL? {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return contents.first { $0.pathExtension == "app" }
    }

}
