import Foundation

public enum SteamArtwork {
    public static func logo(appID: String) -> URL? {
        URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/logo.png")
    }

    public static func cover(appID: String) -> URL? {
        URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/library_600x900_2x.jpg")
    }

    public static func header(appID: String) -> URL? {
        URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/header.jpg")
    }

    public static func screenshotThumbnail(appID: String, hash: String) -> URL? {
        URL(string: "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/\(appID)/\(hash).600x338.jpg")
    }
}

/// The subset of Steam's public `appdetails` response Sommelier uses.
public struct SteamAppDetails: Codable, Hashable, Sendable {
    public struct Genre: Codable, Hashable, Sendable {
        public var id: String?
        public var description: String?
    }

    public struct Category: Codable, Hashable, Sendable {
        public var id: Int?
        public var description: String?
    }

    public struct Screenshot: Codable, Hashable, Sendable {
        public var id: Int?
        public var pathThumbnail: String?
        public var pathFull: String?

        enum CodingKeys: String, CodingKey {
            case id
            case pathThumbnail = "path_thumbnail"
            case pathFull = "path_full"
        }
    }

    public struct ReleaseDate: Codable, Hashable, Sendable {
        public var comingSoon: Bool?
        public var date: String?

        enum CodingKeys: String, CodingKey {
            case comingSoon = "coming_soon"
            case date
        }
    }

    public struct Platforms: Codable, Hashable, Sendable {
        public var windows: Bool?
        public var mac: Bool?
        public var linux: Bool?
    }

    public struct Recommendations: Codable, Hashable, Sendable {
        public var total: Int?
    }

    public struct Metacritic: Codable, Hashable, Sendable {
        public var score: Int?
    }

    public var appID: String?
    public var name: String?
    public var type: String?
    public var shortDescription: String?
    public var developers: [String]?
    public var publishers: [String]?
    public var genres: [Genre]?
    public var releaseDate: ReleaseDate?
    public var platforms: Platforms?
    public var headerImage: String?
    public var capsuleImage: String?
    public var backgroundRaw: String?
    public var screenshots: [Screenshot]?
    public var recommendations: Recommendations?
    public var metacritic: Metacritic?
    public var isFree: Bool?
    public var controllerSupport: String?
    public var categories: [Category]?

    enum CodingKeys: String, CodingKey {
        case appID
        case name
        case type
        case shortDescription = "short_description"
        case developers
        case publishers
        case genres
        case releaseDate = "release_date"
        case platforms
        case headerImage = "header_image"
        case capsuleImage = "capsule_image"
        case backgroundRaw = "background_raw"
        case screenshots
        case recommendations
        case metacritic
        case isFree = "is_free"
        case controllerSupport = "controller_support"
        case categories
    }

    public var iconURL: URL? {
        guard let appID else { return nil }
        return SteamArtwork.logo(appID: appID)
    }

    public var coverURL: URL? {
        guard let appID else { return nil }
        return SteamArtwork.cover(appID: appID) ?? headerImage.flatMap(URL.init(string:))
    }

    public var heroURL: URL? {
        if let headerImage, let url = URL(string: headerImage) { return url }
        guard let appID else { return nil }
        return SteamArtwork.header(appID: appID)
    }

    public var cleanShortDescription: String {
        let entities = [
            "&quot;": "\"", "&amp;": "&", "&#39;": "'", "&apos;": "'",
            "&lt;": "<", "&gt;": ">", "&nbsp;": " ",
        ]
        var text = shortDescription ?? ""
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return text
    }

    public var genreNames: [String] {
        (genres ?? []).compactMap(\.description)
    }

    public var developerLine: String {
        (developers ?? []).joined(separator: ", ")
    }

    public var publisherLine: String {
        (publishers ?? []).joined(separator: ", ")
    }
}

public enum SteamStoreClient {
    private struct Envelope: Decodable {
        var success: Bool
        var data: SteamAppDetails?
    }

    /// Decodes an `appdetails` response. Exposed for offline tests.
    public static func decode(_ data: Data, appID: String) throws -> SteamAppDetails {
        let envelope = try JSONDecoder().decode([String: Envelope].self, from: data)
        guard let entry = envelope[appID], entry.success, var details = entry.data else {
            throw SommelierError.io("Steam returned no details for app \(appID).")
        }
        details.appID = appID
        return details
    }

    public static func fetch(appID: String) throws -> SteamAppDetails {
        try AppPaths.ensureDirectories()
        let cacheDirectory = AppPaths.cache.appendingPathComponent("storefront", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let cacheFile = cacheDirectory.appendingPathComponent("\(appID).json")

        if let data = try? Data(contentsOf: cacheFile),
           var cached = try? decode(data, appID: appID) {
            cached.appID = appID
            return cached
        }

        let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&l=english&cc=us")!
        let data = try HTTP.get(url, timeout: 20)
        let details = try decode(data, appID: appID)
        try? data.write(to: cacheFile, options: .atomic)
        return details
    }
}
