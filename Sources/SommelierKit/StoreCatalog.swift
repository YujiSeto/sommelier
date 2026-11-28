import Foundation

/// A Windows game store that runs inside its own bottle.
///
/// Sommelier does not reimplement stores: it installs the store's **Windows
/// client** into a Wine bottle, so Steam/Epic/GOG see a Windows PC and download
/// the Windows builds themselves. That is exactly how CrossOver does it.
public enum StoreKind: String, Codable, CaseIterable, Sendable {
    case steam
    case epic
    case gog
    case amazon

    public var displayName: String {
        switch self {
        case .steam: return "Steam"
        case .epic: return "Epic Games"
        case .gog: return "GOG"
        case .amazon: return "Amazon Games"
        }
    }

    public var symbol: String {
        switch self {
        case .steam: return "gamecontroller.fill"
        case .epic: return "e.square.fill"
        case .gog: return "g.circle.fill"
        case .amazon: return "a.circle.fill"
        }
    }
}

public enum StoreSupport: String, Codable, Sendable {
    case supported
    case planned

    public var label: String {
        switch self {
        case .supported: return "Ready"
        case .planned: return "Planned"
        }
    }
}

/// Everything needed to install and start a store client.
public struct StoreDefinition: Identifiable, Sendable {
    public var id: StoreKind { kind }

    public let kind: StoreKind
    public let tagline: String
    public let installerURL: URL?
    public let installerName: String
    public let silentArguments: [String]
    /// Path inside the Windows prefix, relative to `drive_c`.
    public let launcherRelativePath: String
    public let support: StoreSupport
    public let notes: String
    public let installerSizeMB: Int

    public var isMSI: Bool {
        installerName.lowercased().hasSuffix(".msi")
    }
}

public enum StoreCatalog {
    /// Steam is the first fully supported store. The 2026 Steam client needs a
    /// `steamwebhelper` shim to render its CEF UI under Wine; Sommelier installs
    /// it automatically (see `StoreManager`).
    public static let steam = StoreDefinition(
        kind: .steam,
        tagline: "The largest indie catalogue, downloaded and updated by Steam itself.",
        installerURL: URL(string: "https://cdn.fastly.steamstatic.com/client/installer/SteamSetup.exe")!,
        installerName: "SteamSetup.exe",
        silentArguments: ["/S"],
        launcherRelativePath: "Program Files (x86)/Steam/Steam.exe",
        support: .supported,
        notes: "Sign in inside Steam's own window. Sommelier never sees your password or Steam Guard code.",
        installerSizeMB: 3
    )

    public static let epic = StoreDefinition(
        kind: .epic,
        tagline: "Epic's Windows launcher. Same bottle architecture; CEF and Easy Anti-Cheat are the hard parts.",
        installerURL: URL(string: "https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncherInstaller.msi"),
        installerName: "EpicGamesLauncherInstaller.msi",
        silentArguments: ["/quiet", "/norestart"],
        launcherRelativePath: "Program Files (x86)/Epic Games/Launcher/Portal/Binaries/Win64/EpicGamesLauncher.exe",
        support: .planned,
        notes: "Planned after Steam is validated: MSI install, then the launcher's CEF fixes.",
        installerSizeMB: 264
    )

    public static let gog = StoreDefinition(
        kind: .gog,
        tagline: "GOG Galaxy, with DRM-free games that are usually the easiest to run.",
        installerURL: URL(string: "https://webinstallers.gog-statics.com/download/GOG_Galaxy_2.0.exe"),
        installerName: "GOG_Galaxy_2.0.exe",
        silentArguments: ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART"],
        launcherRelativePath: "Program Files (x86)/GOG Galaxy/GalaxyClient.exe",
        support: .planned,
        notes: "Planned: GOG games are DRM-free, so they also work with manual offline installers today.",
        installerSizeMB: 100
    )

    public static let amazon = StoreDefinition(
        kind: .amazon,
        tagline: "Amazon Games' Windows app.",
        installerURL: nil,
        installerName: "AmazonGamesSetup.exe",
        silentArguments: ["/S"],
        launcherRelativePath: "Program Files (x86)/Amazon Games/App/AmazonGames.exe",
        support: .planned,
        notes: "Planned: installer endpoint and silent flags still need validation.",
        installerSizeMB: 0
    )

    public static let all: [StoreDefinition] = [steam, epic, gog, amazon]

    public static func definition(for kind: StoreKind) -> StoreDefinition {
        all.first { $0.kind == kind } ?? steam
    }

    public static var supported: [StoreDefinition] {
        all.filter { $0.support == .supported }
    }
}
