import Foundation

/// A game with a known compatibility verdict. The catalog is deliberately
/// small and provenance-labelled: only R.E.P.O. is marked verified by Sommelier
/// itself; the rest are community reports from the CC0 Highball database.
public struct CatalogGame: Identifiable, Codable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        case verified
        case playable
        case community

        public var label: String {
            switch self {
            case .verified: return "VERIFIED"
            case .playable: return "PLAYABLE"
            case .community: return "COMMUNITY"
            }
        }
    }

    public enum Engine: String, Codable, Sendable {
        case metal
        case standard
    }

    public var id: String { steamAppID }
    public var title: String
    public var steamAppID: String
    public var status: Status
    public var engine: Engine
    public var renderer: String
    public var summary: String
    public var notes: String
    public var source: String
    public var sourceURL: String?

    public var steamURL: URL {
        URL(string: "steam://store/\(steamAppID)")!
    }

    public init(
        title: String, steamAppID: String, status: Status, engine: Engine,
        renderer: String, summary: String, notes: String, source: String,
        sourceURL: String? = nil
    ) {
        self.title = title
        self.steamAppID = steamAppID
        self.status = status
        self.engine = engine
        self.renderer = renderer
        self.summary = summary
        self.notes = notes
        self.source = source
        self.sourceURL = sourceURL
    }
}

public enum GameCatalog {
    public static let games: [CatalogGame] = [
        CatalogGame(
            title: "R.E.P.O.",
            steamAppID: "3241660",
            status: .verified,
            engine: .metal,
            renderer: "DXMT",
            summary: "Co-op horror with proximity voice chat. Unity 6 / Direct3D 11.1.",
            notes: "Verified on this M5 Pro with the Metal Engine (DXMT): 1800×1169 through Steam, Steamworks initialized. Set Display Mode to Fullscreen and 1800×1169 in the game. Voice chat needs microphone permission and a Steam restart.",
            source: "Sommelier test",
            sourceURL: "https://github.com/YujiSeto/sommelier/releases/tag/v0.4.0"
        ),
        CatalogGame(
            title: "Palworld",
            steamAppID: "1623730",
            status: .community,
            engine: .metal,
            renderer: "DXMT",
            summary: "Open-world survival crafting with creatures. Reported running on this Mac.",
            notes: "Your report: opened and ran on this Mac through the Metal Engine. Long-session and multiplayer not verified. Start at Fullscreen 1800×1169 with High quality, and drop one step if busy scenes stutter.",
            source: "User report (this Mac)",
            sourceURL: "https://github.com/YujiSeto/sommelier"
        ),
        CatalogGame(
            title: "Lethal Company",
            steamAppID: "1966720",
            status: .community,
            engine: .metal,
            renderer: "DXMT",
            summary: "Co-op sci-fi horror. Boots with no configuration on DXMT.",
            notes: "Community report: boots with no configuration and runs smoothly at around 120 fps on an M5; stable in a ten-minute session.",
            source: "Highball DB",
            sourceURL: "https://github.com/gauthierpiarrette/highball-db"
        ),
        CatalogGame(
            title: "Among Us",
            steamAppID: "945360",
            status: .community,
            engine: .metal,
            renderer: "DXMT",
            summary: "Social deduction; online play is the whole game.",
            notes: "Community report: perfect on DXMT in a short session. Online play was not explicitly verified by the reporter.",
            source: "Highball DB",
            sourceURL: "https://github.com/gauthierpiarrette/highball-db"
        ),
        CatalogGame(
            title: "Hades II",
            steamAppID: "1145350",
            status: .community,
            engine: .metal,
            renderer: "DXMT",
            summary: "Action roguelike. Community-reported working.",
            notes: "Community report: reported working through DXMT. No long-session measurement in the local database.",
            source: "Highball DB",
            sourceURL: "https://github.com/gauthierpiarrette/highball-db"
        ),
        CatalogGame(
            title: "Balatro",
            steamAppID: "2379780",
            status: .community,
            engine: .metal,
            renderer: "DXMT",
            summary: "Poker roguelike. Also has a native Mac build on Steam.",
            notes: "Community report: works on DXMT. If you own it, the native macOS build may be the better choice.",
            source: "Highball DB",
            sourceURL: "https://github.com/gauthierpiarrette/highball-db"
        ),
        CatalogGame(
            title: "Vampire Survivors",
            steamAppID: "1794680",
            status: .community,
            engine: .metal,
            renderer: "DXMT",
            summary: "Bullet-heaven roguelite. Also has a native Mac build on Steam.",
            notes: "Community report: trivial load and works on DXMT (M4 report). The native macOS build may be preferable if available.",
            source: "Highball DB",
            sourceURL: "https://github.com/gauthierpiarrette/highball-db"
        ),
    ]
}
