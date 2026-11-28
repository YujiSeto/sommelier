import Foundation

/// Loads and saves bottles (`bottles/<id>/bottle.json`).
public final class BottleStore {
    public init() {}

    public func list() -> [Bottle] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: AppPaths.bottles,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var bottles: [Bottle] = []
        for directory in contents {
            let metadata = directory.appendingPathComponent("bottle.json")
            guard FileManager.default.fileExists(atPath: metadata.path) else { continue }
            if let bottle = try? JSONCoding.read(Bottle.self, from: metadata) {
                bottles.append(bottle)
            }
        }
        return bottles.sorted { lhs, rhs in
            let left = lhs.lastPlayedAt ?? lhs.createdAt
            let right = rhs.lastPlayedAt ?? rhs.createdAt
            return left > right
        }
    }

    public func load(id: String) throws -> Bottle {
        let metadata = AppPaths.bottleMetadata(id: id)
        guard FileManager.default.fileExists(atPath: metadata.path) else {
            throw SommelierError.bottleNotFound(id)
        }
        return try JSONCoding.read(Bottle.self, from: metadata)
    }

    public func save(_ bottle: Bottle) throws {
        try JSONCoding.write(bottle, to: bottle.metadataURL)
    }

    public func create(
        name: String,
        game: GameTarget,
        runtimeID: String,
        recipeID: String? = nil,
        renderer: Renderer = .auto
    ) throws -> Bottle {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SommelierError.io("A bottle needs a name.")
        }
        let executable = game.executableURL
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw SommelierError.invalidExecutable(executable.path)
        }

        try AppPaths.ensureDirectories()
        let bottle = Bottle(
            name: trimmed,
            game: game,
            runtimeID: runtimeID,
            recipeID: recipeID,
            renderer: renderer
        )
        try FileManager.default.createDirectory(at: bottle.directoryURL, withIntermediateDirectories: true)
        try save(bottle)
        return bottle
    }

    /// Creates a bottle for a store launcher. The Windows executable does not
    /// exist yet (it is installed into the prefix afterwards), so the usual
    /// "executable must exist" check is skipped.
    public func createStoreBottle(kind: StoreKind, runtimeID: String, name: String? = nil) throws -> Bottle {
        try AppPaths.ensureDirectories()
        let definition = StoreCatalog.definition(for: kind)
        let id = Bottle.makeID()
        let launcher = AppPaths.bottlePrefix(id: id)
            .appendingPathComponent("drive_c")
            .appendingPathComponent(definition.launcherRelativePath)

        let bottle = Bottle(
            id: id,
            name: name ?? definition.kind.displayName,
            game: GameTarget(executablePath: launcher.path, source: .manual),
            runtimeID: runtimeID,
            store: kind
        )
        try FileManager.default.createDirectory(at: bottle.directoryURL, withIntermediateDirectories: true)
        try save(bottle)
        return bottle
    }

    /// Removes the bottle, its prefix and its logs.
    public func delete(id: String, removeLogs: Bool = true) throws {
        let directory = AppPaths.bottleDirectory(id: id)
        guard FileManager.default.fileExists(atPath: directory.path) else {
            throw SommelierError.bottleNotFound(id)
        }
        try FileManager.default.removeItem(at: directory)
        if removeLogs {
            try? FileManager.default.removeItem(at: AppPaths.logDirectory(bottleID: id))
        }
    }

    public func find(_ query: String) -> Bottle? {
        let all = list()
        if let exact = all.first(where: { $0.id == query }) { return exact }
        let lowered = query.lowercased()
        if let named = all.first(where: { $0.name.lowercased() == lowered }) { return named }
        let partial = all.filter { $0.name.lowercased().contains(lowered) || $0.id.hasPrefix(lowered) }
        return partial.count == 1 ? partial.first : nil
    }

    @discardableResult
    public func update(id: String, _ mutate: (inout Bottle) throws -> Void) throws -> Bottle {
        var bottle = try load(id: id)
        try mutate(&bottle)
        try save(bottle)
        return bottle
    }
}
