import Foundation

/// Filesystem locations used by Sommelier.
///
/// Everything mutable lives under one "home" directory so a user can back up,
/// inspect, or delete the whole cellar without touching system files:
///
///     ~/Library/Application Support/Sommelier/
///       runtimes/          installed Wine runtimes (one directory per runtime)
///       bottles/           one directory per game (prefix + bottle.json)
///       logs/              one directory per bottle, one file per launch
///       recipes/           user-supplied recipes that override bundled ones
///       cache/             downloaded archives and winetricks
///
/// `SOMMELIER_HOME` overrides the root, which the test suite uses to sandbox itself.
public enum AppPaths {
    public static var home: URL {
        let env = ProcessInfo.processInfo.environment["SOMMELIER_HOME"] ?? ""
        if !env.isEmpty {
            return URL(fileURLWithPath: (env as NSString).expandingTildeInPath, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Sommelier", isDirectory: true)
    }

    public static var runtimes: URL { home.appendingPathComponent("runtimes", isDirectory: true) }
    public static var bottles: URL { home.appendingPathComponent("bottles", isDirectory: true) }
    public static var logs: URL { home.appendingPathComponent("logs", isDirectory: true) }
    public static var userRecipes: URL { home.appendingPathComponent("recipes", isDirectory: true) }
    public static var cache: URL { home.appendingPathComponent("cache", isDirectory: true) }
    public static var updates: URL { home.appendingPathComponent("updates", isDirectory: true) }
    public static var winetricks: URL { cache.appendingPathComponent("winetricks", isDirectory: false) }

    /// Creates the directory tree if needed. Safe to call repeatedly.
    public static func ensureDirectories() throws {
        for directory in [home, runtimes, bottles, logs, userRecipes, cache, updates] {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                throw SommelierError.io("Could not create \(directory.path): \(error.localizedDescription)")
            }
        }
    }

    /// Directories that may contain recipes, in ascending priority order.
    ///
    /// Later directories win when two recipes share an id, which lets a user
    /// override a bundled recipe without deleting it.
    public static var recipeSearchPaths: [URL] {
        var paths: [URL] = []
        if let extra = ProcessInfo.processInfo.environment["SOMMELIER_RECIPES"], !extra.isEmpty {
            for component in extra.split(separator: ":") {
                paths.append(URL(fileURLWithPath: (String(component) as NSString).expandingTildeInPath, isDirectory: true))
            }
        }
        // Bundled with a .app.
        if let resource = Bundle.main.resourceURL {
            paths.append(resource.appendingPathComponent("recipes", isDirectory: true))
        }
        // A CLI shipped inside Sommelier.app: Contents/Resources/bin/sommelier.
        let executable = URL(fileURLWithPath: CommandLine.arguments.first ?? "")
            .resolvingSymlinksInPath()
        let executableDirectory = executable.deletingLastPathComponent()
        paths.append(executableDirectory.appendingPathComponent("../recipes", isDirectory: true).standardizedFileURL)
        paths.append(executableDirectory.appendingPathComponent("../Resources/recipes", isDirectory: true).standardizedFileURL)

        // Running from a source checkout (`swift run` or a Release build).
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        paths.append(cwd.appendingPathComponent("Resources/recipes", isDirectory: true))
        paths.append(cwd.appendingPathComponent("recipes", isDirectory: true))
        // User overrides.
        paths.append(userRecipes)
        return paths
    }

    /// Directories that may contain app resources (`steam/`, `recipes/`, …).
    public static var assetSearchPaths: [URL] {
        var paths: [URL] = []
        if let extra = ProcessInfo.processInfo.environment["SOMMELIER_ASSETS"], !extra.isEmpty {
            paths.append(URL(fileURLWithPath: (extra as NSString).expandingTildeInPath, isDirectory: true))
        }
        if let resource = Bundle.main.resourceURL {
            paths.append(resource)
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        paths.append(cwd.appendingPathComponent("Resources", isDirectory: true))
        paths.append(cwd)

        let executable = URL(fileURLWithPath: CommandLine.arguments.first ?? "").resolvingSymlinksInPath()
        let executableDirectory = executable.deletingLastPathComponent()
        paths.append(executableDirectory)
        paths.append(executableDirectory.deletingLastPathComponent())
        paths.append(executableDirectory.deletingLastPathComponent().appendingPathComponent("Resources", isDirectory: true))
        return paths
    }

    /// Finds a bundled resource, for example `steam/steamwebhelper.exe`.
    public static func asset(_ relativePath: String) -> URL? {
        for base in assetSearchPaths {
            let candidate = base.appendingPathComponent(relativePath)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public static func bottleDirectory(id: String) -> URL {
        bottles.appendingPathComponent(id, isDirectory: true)
    }

    public static func bottlePrefix(id: String) -> URL {
        bottleDirectory(id: id).appendingPathComponent("prefix", isDirectory: true)
    }

    public static func bottleMetadata(id: String) -> URL {
        bottleDirectory(id: id).appendingPathComponent("bottle.json", isDirectory: false)
    }

    public static func logDirectory(bottleID: String) -> URL {
        logs.appendingPathComponent(bottleID, isDirectory: true)
    }

    public static func runtimeDirectory(id: String) -> URL {
        runtimes.appendingPathComponent(id, isDirectory: true)
    }
}
