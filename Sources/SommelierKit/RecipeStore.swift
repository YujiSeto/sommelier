import Foundation

public struct RecipeLoadIssue: Sendable, Hashable {
    public let url: URL
    public let message: String
}

/// Loads recipes from bundled and user directories.
///
/// Later search paths override earlier ones by id, so a user recipe can fix a
/// bundled one without editing the app bundle.
public final class RecipeStore {
    private let searchPaths: [URL]

    public init(searchPaths: [URL] = AppPaths.recipeSearchPaths) {
        self.searchPaths = searchPaths
    }

    public func load() -> (recipes: [Recipe], issues: [RecipeLoadIssue]) {
        var byID: [String: Recipe] = [:]
        var issues: [RecipeLoadIssue] = []

        for directory in searchPaths {
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            )) ?? []

            for file in files where file.pathExtension.lowercased() == "json" {
                do {
                    let recipe = try JSONCoding.read(Recipe.self, from: file)
                    try recipe.validate()
                    byID[recipe.id] = recipe
                } catch {
                    issues.append(RecipeLoadIssue(
                        url: file,
                        message: (error as? SommelierError)?.description ?? error.localizedDescription
                    ))
                }
            }
        }

        let recipes = byID.values.sorted {
            if $0.title != $1.title { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return $0.id < $1.id
        }
        return (recipes, issues)
    }

    public func all() -> [Recipe] { load().recipes }

    public func recipe(id: String) -> Recipe? {
        all().first { $0.id == id }
    }

    /// Best recipe for a game, preferring an app id match and the most proven entry.
    public func match(gameName: String, appID: String? = nil) -> Recipe? {
        let candidates = all().filter { $0.matches(gameName: gameName, appID: appID) }
        return candidates.sorted { lhs, rhs in
            if lhs.status.rank != rhs.status.rank { return lhs.status.rank > rhs.status.rank }
            return lhs.steps.count > rhs.steps.count
        }.first
    }

    @discardableResult
    public func validate(path: URL) throws -> Recipe {
        let recipe = try JSONCoding.read(Recipe.self, from: path)
        try recipe.validate()
        return recipe
    }
}
