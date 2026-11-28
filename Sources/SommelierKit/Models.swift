import Foundation

// MARK: - Runtimes

public enum RuntimeKind: String, Codable, CaseIterable, Sendable {
    case wine
    case gptk
    case crossover
    case custom

    public var displayName: String {
        switch self {
        case .wine: return "Wine"
        case .gptk: return "Game Porting Toolkit"
        case .crossover: return "CrossOver"
        case .custom: return "Custom"
        }
    }
}

public enum RuntimeArch: String, Codable, CaseIterable, Sendable {
    case x86_64
    case arm64

    public var displayName: String {
        switch self {
        case .x86_64: return "x86_64 (Rosetta 2)"
        case .arm64: return "arm64 (native)"
        }
    }
}

/// An installed Wine-compatible runtime on disk.
public struct WineRuntime: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var displayName: String
    public var version: String
    public var kind: RuntimeKind
    public var arch: RuntimeArch
    /// Root directory of the installation. May be an .app bundle or a plain prefix tree.
    public var installPath: String
    public var sourceURL: String?
    public var installedAt: Date
    public var notes: String?

    public init(
        id: String,
        displayName: String,
        version: String,
        kind: RuntimeKind,
        arch: RuntimeArch,
        installPath: String,
        sourceURL: String? = nil,
        installedAt: Date = Date(),
        notes: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.version = version
        self.kind = kind
        self.arch = arch
        self.installPath = installPath
        self.sourceURL = sourceURL
        self.installedAt = installedAt
        self.notes = notes
    }

    public var installURL: URL {
        URL(fileURLWithPath: installPath, isDirectory: true)
    }

    /// Root of a Highball-style graphics engine, when this runtime is one.
    /// Layout: `<root>/engine` (Wine), `<root>/frameworks`, `<root>/renderers/dxmt/wine`.
    public var graphicsEngineRoot: URL? {
        let root = installURL.deletingLastPathComponent()
        let overlay = root.appendingPathComponent("renderers/dxmt/wine", isDirectory: true)
        guard FileManager.default.fileExists(atPath: overlay.path) else { return nil }
        return root
    }

    /// The real Wine loader inside this installation.
    ///
    /// Gcenx builds ship as `Wine Devel.app/Contents/Resources/wine/bin/wine`;
    /// Homebrew GPTK installs to `lib/wine/bin/wine`; CrossOver keeps its own layout.
    public func wineBinary() throws -> URL {
        let root = installURL
        let candidates = [
            root.appendingPathComponent("Contents/Resources/wine/bin/wine"),
            root.appendingPathComponent("bin/wine"),
            root.appendingPathComponent("bin/wine64"),
            root.appendingPathComponent("wine/bin/wine"),
            root.appendingPathComponent("Contents/Resources/wine/bin/wine64"),
        ]
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        // Fall back to a bounded search for unusual custom layouts (GPTK, CrossOver).
        if let found = Self.firstWineBinary(under: root, depth: 6) {
            return found
        }
        throw SommelierError.invalidRuntime("no Wine loader found under \(installPath)")
    }

    public var wineRoot: URL? {
        (try? wineBinary())?.deletingLastPathComponent().deletingLastPathComponent()
    }

    static func firstWineBinary(under directory: URL, depth: Int) -> URL? {
        guard depth > 0 else { return nil }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        for item in contents {
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                if let found = firstWineBinary(under: item, depth: depth - 1) { return found }
            } else if item.lastPathComponent == "wine",
                      FileManager.default.isExecutableFile(atPath: item.path) {
                return item
            }
        }
        return nil
    }
}

// MARK: - Games and bottles

public enum Renderer: String, Codable, CaseIterable, Sendable {
    case auto
    case wined3d
    case dxvk
    case dxmt
    case d3dmetal

    public var displayName: String {
        switch self {
        case .auto: return "Automatic"
        case .wined3d: return "WineD3D (OpenGL)"
        case .dxvk: return "DXVK (Vulkan → Metal)"
        case .dxmt: return "DXMT (Direct3D 11 → Metal)"
        case .d3dmetal: return "D3DMetal (GPTK)"
        }
    }

    public var explanation: String {
        switch self {
        case .auto:
            return "Uses DXVK when it is installed in the bottle, otherwise WineD3D."
        case .wined3d:
            return "Wine's built-in Direct3D → OpenGL layer. The most compatible fallback, but slow."
        case .dxvk:
            return "Translates Direct3D 10/11 to Vulkan, then MoltenVK to Metal. Best free performance; Direct3D 9 falls back to WineD3D."
        case .dxmt:
            return "Direct3D 10/11 straight to Metal through the Metal Engine. Required by Unity 6 games that ask for feature level 11_1, which DXVK cannot provide on MoltenVK."
        case .d3dmetal:
            return "Apple's D3DMetal from the Game Porting Toolkit. Requires a GPTK runtime you installed from Apple."
        }
    }
}

public enum GameSource: String, Codable, CaseIterable, Sendable {
    case manual
    case steam
    case gog
    case itch
    case epic

    public var displayName: String {
        switch self {
        case .manual: return "Manual"
        case .steam: return "Steam"
        case .gog: return "GOG"
        case .itch: return "itch.io"
        case .epic: return "Epic"
        }
    }
}

public enum CompatStatus: String, Codable, CaseIterable, Sendable {
    case verified
    case playable
    case launchable
    case broken
    case unverified

    public var displayName: String {
        switch self {
        case .verified: return "Verified"
        case .playable: return "Playable"
        case .launchable: return "Launches"
        case .broken: return "Broken"
        case .unverified: return "Unverified"
        }
    }

    public var symbol: String {
        switch self {
        case .verified: return "checkmark.seal.fill"
        case .playable: return "checkmark.circle.fill"
        case .launchable: return "exclamationmark.circle.fill"
        case .broken: return "xmark.octagon.fill"
        case .unverified: return "questionmark.circle"
        }
    }

    /// Higher is better. Used to sort recipes when several match a game.
    public var rank: Int {
        switch self {
        case .verified: return 4
        case .playable: return 3
        case .launchable: return 2
        case .unverified: return 1
        case .broken: return 0
        }
    }
}

public struct GameTarget: Codable, Hashable, Sendable {
    public var executablePath: String
    public var workingDirectory: String?
    public var arguments: [String]
    public var source: GameSource
    public var appID: String?

    public init(
        executablePath: String,
        workingDirectory: String? = nil,
        arguments: [String] = [],
        source: GameSource = .manual,
        appID: String? = nil
    ) {
        self.executablePath = executablePath
        self.workingDirectory = workingDirectory
        self.arguments = arguments
        self.source = source
        self.appID = appID
    }

    public var executableURL: URL { URL(fileURLWithPath: executablePath) }

    public var resolvedWorkingDirectory: URL {
        if let workingDirectory, !workingDirectory.isEmpty {
            return URL(fileURLWithPath: workingDirectory, isDirectory: true)
        }
        return executableURL.deletingLastPathComponent()
    }
}

/// A per-game Windows prefix plus everything Sommelier knows about how to run it.
public struct Bottle: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var game: GameTarget
    public var runtimeID: String
    public var recipeID: String?
    public var renderer: Renderer
    public var environment: [String: String]
    public var dllOverrides: [String: String]
    public var appliedSteps: [String]
    public var createdAt: Date
    public var lastPlayedAt: Date?
    public var compat: CompatStatus
    public var notes: String
    /// Set for store bottles (Steam, Epic, GOG, Amazon). `nil` means a game bottle.
    public var store: StoreKind?

    public init(
        id: String = Bottle.makeID(),
        name: String,
        game: GameTarget,
        runtimeID: String,
        recipeID: String? = nil,
        renderer: Renderer = .auto,
        environment: [String: String] = [:],
        dllOverrides: [String: String] = [:],
        appliedSteps: [String] = [],
        createdAt: Date = Date(),
        lastPlayedAt: Date? = nil,
        compat: CompatStatus = .unverified,
        notes: String = "",
        store: StoreKind? = nil
    ) {
        self.id = id
        self.name = name
        self.game = game
        self.runtimeID = runtimeID
        self.recipeID = recipeID
        self.renderer = renderer
        self.environment = environment
        self.dllOverrides = dllOverrides
        self.appliedSteps = appliedSteps
        self.createdAt = createdAt
        self.lastPlayedAt = lastPlayedAt
        self.compat = compat
        self.notes = notes
        self.store = store
    }

    public var isStore: Bool { store != nil }

    public var prefixURL: URL { AppPaths.bottlePrefix(id: id) }
    public var directoryURL: URL { AppPaths.bottleDirectory(id: id) }
    public var metadataURL: URL { AppPaths.bottleMetadata(id: id) }

    public static func makeID() -> String {
        UUID().uuidString.prefix(8).lowercased()
    }
}

// MARK: - Recipes

public struct RecipeStep: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case winetricks
        case dllOverride
        case env
        case registry
    }

    public var type: Kind
    /// `winetricks`: verbs to pass to winetricks.
    public var verbs: [String]?
    /// `dllOverride` / `registry`: the DLL name or registry value name.
    public var name: String?
    /// `dllOverride` / `env` / `registry`: the value.
    public var value: String?
    /// `registry`: full key path, e.g. `HKEY_CURRENT_USER\\Software\\Wine`.
    public var key: String?

    public init(type: Kind, verbs: [String]? = nil, name: String? = nil, value: String? = nil, key: String? = nil) {
        self.type = type
        self.verbs = verbs
        self.name = name
        self.value = value
        self.key = key
    }

    /// Stable identifier used to remember which steps already ran in a bottle.
    public var stepID: String {
        switch type {
        case .winetricks:
            return "winetricks:\((verbs ?? []).joined(separator: ","))"
        case .dllOverride:
            return "dll:\(name ?? ""):\(value ?? "")"
        case .env:
            return "env:\(name ?? ""):\(value ?? "")"
        case .registry:
            return "reg:\(key ?? ""):\(name ?? ""):\(value ?? "")"
        }
    }

    public var summary: String {
        switch type {
        case .winetricks: return "Install \(((verbs ?? []).joined(separator: ", ")))"
        case .dllOverride: return "Use \(value ?? "?") for \(name ?? "?")"
        case .env: return "Set \(name ?? "?")=\(value ?? "")"
        case .registry: return "Registry \(name ?? "?") = \(value ?? "")"
        }
    }
}

public struct TestReport: Codable, Hashable, Sendable {
    public var macOS: String?
    public var chip: String?
    public var runtime: String?
    public var result: CompatStatus
    public var date: String?
    public var notes: String?
}

public struct Recipe: Codable, Identifiable, Hashable, Sendable {
    public var schemaVersion: Int
    public var id: String
    public var title: String
    public var aliases: [String]?
    public var steamAppID: Int?
    public var engine: String?
    public var status: CompatStatus
    public var summary: String?
    public var notes: String?
    public var requirements: [String]?
    public var steps: [RecipeStep]
    public var launchArguments: [String]?
    public var environment: [String: String]?
    public var testedOn: [TestReport]?
    public var sources: [String]?
    public var updatedAt: String?
    public var author: String?

    public init(
        schemaVersion: Int = 1,
        id: String,
        title: String,
        aliases: [String]? = nil,
        steamAppID: Int? = nil,
        engine: String? = nil,
        status: CompatStatus = .unverified,
        summary: String? = nil,
        notes: String? = nil,
        requirements: [String]? = nil,
        steps: [RecipeStep] = [],
        launchArguments: [String]? = nil,
        environment: [String: String]? = nil,
        testedOn: [TestReport]? = nil,
        sources: [String]? = nil,
        updatedAt: String? = nil,
        author: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.aliases = aliases
        self.steamAppID = steamAppID
        self.engine = engine
        self.status = status
        self.summary = summary
        self.notes = notes
        self.requirements = requirements
        self.steps = steps
        self.launchArguments = launchArguments
        self.environment = environment
        self.testedOn = testedOn
        self.sources = sources
        self.updatedAt = updatedAt
        self.author = author
    }

    /// A recipe is usable when it has an id, a title and at least one valid step.
    public func validate() throws {
        guard schemaVersion == 1 else {
            throw SommelierError.recipeInvalid(id: id, reason: "unsupported schemaVersion \(schemaVersion)")
        }
        guard !id.isEmpty, id.range(of: "^[a-z0-9][a-z0-9._-]*$", options: .regularExpression) != nil else {
            throw SommelierError.recipeInvalid(id: id, reason: "id must be lowercase kebab-case")
        }
        guard !title.isEmpty else {
            throw SommelierError.recipeInvalid(id: id, reason: "title is required")
        }
        for step in steps {
            switch step.type {
            case .winetricks:
                guard !(step.verbs ?? []).isEmpty else {
                    throw SommelierError.recipeInvalid(id: id, reason: "winetricks step needs at least one verb")
                }
            case .dllOverride, .env:
                guard let name = step.name, !name.isEmpty, step.value != nil else {
                    throw SommelierError.recipeInvalid(id: id, reason: "\(step.type.rawValue) step needs name and value")
                }
            case .registry:
                guard let key = step.key, !key.isEmpty, let name = step.name, !name.isEmpty else {
                    throw SommelierError.recipeInvalid(id: id, reason: "registry step needs key, name and value")
                }
            }
        }
    }

    public func matches(gameName: String, appID: String?) -> Bool {
        if let appID, let steamAppID, String(steamAppID) == appID { return true }
        let normalized = Recipe.normalize(gameName)
        if Recipe.normalize(title) == normalized { return true }
        for alias in aliases ?? [] where Recipe.normalize(alias) == normalized { return true }
        return false
    }

    public static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
