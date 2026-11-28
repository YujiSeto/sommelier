import AppKit
import SwiftUI
import SommelierKit

struct StoreGameDetailView: View {
    @EnvironmentObject var model: AppModel
    let game: StoreGame

    private var details: SteamAppDetails? { model.storeDetails[game.appID] }
    private var tested: CatalogGame? { GameCatalog.games.first { $0.steamAppID == game.appID } }
    private var coverURL: URL? { details?.coverURL ?? SteamArtwork.cover(appID: game.appID) }
    private var headerURL: URL? { details?.heroURL ?? SteamArtwork.header(appID: game.appID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 20) {
                    cover
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(details?.name ?? game.name)
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .lineLimit(2)
                            statusBadge
                            Spacer(minLength: 0)
                        }

                        Text(details?.cleanShortDescription ?? "Installed in Steam.")
                            .font(.callout)
                            .foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)

                        metadata

                        HStack(spacing: 10) {
                            Button {
                                model.playStoreGame(game)
                            } label: {
                                Label("Play", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .font(.caption)

                            Button {
                                model.openSteamStorePage(appID: game.appID, title: game.name)
                            } label: {
                                Label("Steam page", systemImage: "safari")
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)

                            Button {
                                let path = game.installDirectory
                                if FileManager.default.fileExists(atPath: path) {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                } else if let prefix = model.steamBottle?.prefixURL {
                                    NSWorkspace.shared.open(prefix)
                                }
                            } label: {
                                Label("Reveal", systemImage: "folder")
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)
                        }

                        engineRow
                    }
                }

                if let tested {
                    Card("Compatibility") {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(tested.notes)
                                .font(.caption)
                                .foregroundStyle(Theme.subtle)
                            Text("Source: \(tested.source)")
                                .font(.caption2)
                                .foregroundStyle(Theme.subtle)
                        }
                    }
                }

                recommendation
                screenshots
            }
            .padding(26)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { model.loadStoreDetails(appID: game.appID) }
    }

    private var cover: some View {
        AsyncImage(url: coverURL) { phase in
            switch phase {
            case let .success(image):
                image.resizable().scaledToFill()
            case .failure:
                AsyncImage(url: headerURL) { fallback in
                    if let fallback = fallback.image {
                        fallback.resizable().scaledToFill()
                    } else {
                        coverPlaceholder
                    }
                }
            default:
                coverPlaceholder
            }
        }
        .frame(width: 230, height: 345)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08)))
    }

    private var coverPlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Theme.card)
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accent.opacity(0.7))
        }
    }

    private var statusBadge: some View {
        let (label, color): (String, Color) = {
            guard let tested else { return ("UNTESTED", .secondary) }
            switch tested.status {
            case .verified: return ("VERIFIED", .green)
            case .playable: return ("PLAYABLE", .blue)
            case .community: return ("COMMUNITY", Color.orange)
            }
        }()
        return Text(label)
            .font(.system(size: 8, weight: .bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let developer = details?.developerLine, !developer.isEmpty {
                metaLine("Developer", developer)
            }
            if let publisher = details?.publisherLine, !publisher.isEmpty {
                metaLine("Publisher", publisher)
            }
            if let release = details?.releaseDate?.date, !release.isEmpty {
                metaLine("Released", release)
            }
            if let genres = details?.genreNames, !genres.isEmpty {
                metaLine("Genres", genres.joined(separator: " · "))
            }
            metaLine("Steam", "appid \(game.appID)")
        }
    }

    private func metaLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Theme.subtle)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
    }

    private var engineRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "memorychip")
                .foregroundStyle(Theme.accent)
            Text(model.steamUsesMetalEngine ? "Running through the Metal Engine (DXMT)" : "Running through the standard Wine engine")
                .font(.caption)
                .foregroundStyle(Theme.subtle)
            if !model.steamUsesMetalEngine {
                Button("Use Metal Engine") { model.useMetalEngine() }
                    .font(.caption)
                    .buttonStyle(.bordered)
            }
        }
    }

    private var recommendation: some View {
        let rec = model.graphicsRecommendation
        return Card("Recommended for \(rec.chip)") {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text("\(rec.resolution) · \(rec.quality) · Fullscreen")
                        .font(.callout.weight(.medium))
                    Spacer()
                    Button {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString("Fullscreen\nResolution: \(rec.resolution)\nQuality: \(rec.quality)", forType: .string)
                    } label: {
                        Label("Copy settings", systemImage: "doc.on.doc")
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                }
                Text(rec.summary)
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
                Text("Sommelier chooses the renderer automatically. Resolution, fullscreen and quality are set in the game's own graphics menu; this is a starting point for \(rec.memoryGB) GB / \(rec.chip), not a guarantee.")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
            }
        }
    }

    @ViewBuilder
    private var screenshots: some View {
        if let shots = details?.screenshots, !shots.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Screenshots")
                    .font(.system(.headline, design: .rounded))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(shots.prefix(6).enumerated()), id: \.offset) { _, shot in
                            AsyncImage(url: shot.pathThumbnail.flatMap(URL.init(string:))) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    RoundedRectangle(cornerRadius: 6).fill(Theme.card)
                                }
                            }
                            .frame(width: 300, height: 169)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }
}
