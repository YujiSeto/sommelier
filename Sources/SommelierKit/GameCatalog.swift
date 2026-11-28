import Foundation

/// A game known to work with the Metal Engine (DXMT).
///
/// The catalog is deliberately small: it lists games that have been run through
/// DXMT, without verification tiers or report metadata. Results can still vary
/// by game version and by the rest of the system.
public struct CatalogGame: Identifiable, Codable, Hashable, Sendable {
    public enum Engine: String, Codable, Sendable {
        case metal
        case standard
    }

    public var id: String { steamAppID }
    public var title: String
    public var steamAppID: String
    public var engine: Engine
    public var renderer: String
    public var summary: String
    public var notes: String

    public var steamURL: URL {
        URL(string: "steam://store/\(steamAppID)")!
    }

    public init(
        title: String,
        steamAppID: String,
        engine: Engine,
        renderer: String,
        summary: String,
        notes: String
    ) {
        self.title = title
        self.steamAppID = steamAppID
        self.engine = engine
        self.renderer = renderer
        self.summary = summary
        self.notes = notes
    }
}

public enum GameCatalog {
    public static let games: [CatalogGame] = [
        CatalogGame(
            title: "R.E.P.O.",
            steamAppID: "3241660",
            engine: .metal,
            renderer: "DXMT",
            summary: "Co-op horror with proximity voice chat. Unity 6 / Direct3D 11.1.",
            notes: "Runs through DXMT. Set Display Mode to Fullscreen and 1800×1169 in the game. Voice chat needs microphone permission and a Steam restart."
        ),
        CatalogGame(
            title: "Palworld",
            steamAppID: "1623730",
            engine: .metal,
            renderer: "DXMT",
            summary: "Open-world survival crafting with creatures.",
            notes: "Runs through DXMT. Start at Fullscreen 1800×1169 with High quality; lower one step if busy scenes stutter."
        ),
        CatalogGame(
            title: "Lethal Company",
            steamAppID: "1966720",
            engine: .metal,
            renderer: "DXMT",
            summary: "Co-op sci-fi horror.",
            notes: "Runs through DXMT with no extra configuration."
        ),
        CatalogGame(
            title: "Among Us",
            steamAppID: "945360",
            engine: .metal,
            renderer: "DXMT",
            summary: "Social deduction.",
            notes: "Runs through DXMT."
        ),
        CatalogGame(
            title: "Hades II",
            steamAppID: "1145350",
            engine: .metal,
            renderer: "DXMT",
            summary: "Action roguelike.",
            notes: "Runs through DXMT."
        ),
        CatalogGame(
            title: "Balatro",
            steamAppID: "2379780",
            engine: .metal,
            renderer: "DXMT",
            summary: "Poker roguelike. A native Mac build also exists.",
            notes: "Runs through DXMT. If you own it, the native macOS build may be the better choice."
        ),
        CatalogGame(
            title: "Vampire Survivors",
            steamAppID: "1794680",
            engine: .metal,
            renderer: "DXMT",
            summary: "Bullet-heaven roguelite. A native Mac build also exists.",
            notes: "Runs through DXMT. If you own it, the native macOS build may be preferable."
        ),
    ]
}
