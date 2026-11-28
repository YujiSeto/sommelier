import SwiftUI
import SommelierKit

struct CatalogView: View {
    @EnvironmentObject var model: AppModel

    private var games: [CatalogGame] {
        let all = GameCatalog.games
        let search = model.catalogSearch
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        let needle = search.lowercased()
        return all.filter {
            $0.title.lowercased().contains(needle)
                || $0.steamAppID.contains(needle)
                || $0.summary.lowercased().contains(needle)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                setupCard
                searchField
                ForEach(games) { game in
                    gameCard(game)
                }
                Text("A short list of games known to work with the Metal Engine (DXMT). No tiers or badges — just the settings that matter. Results can vary by game version and updates.")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
            }
            .padding(26)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            model.refresh()
            model.refreshStoreGames()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Catalog")
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text("Games that work with DXMT. One setup button installs everything they need.")
                .font(.caption)
                .foregroundStyle(Theme.subtle)
        }
    }

    private var setupCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.catalogSetupNeeded ? "Set up this Mac" : "Your Mac is ready")
                            .font(.system(.headline, design: .rounded))
                        Text(model.catalogSetupNeeded
                             ? "One button installs the Wine runtime, Steam and the Metal Engine (DXMT). Steam sign-in is the only manual step."
                             : "Wine, Steam and the Metal Engine are installed. Pick a game below.")
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    if !model.catalogSetupNeeded && !model.isSettingUp {
                        Text("READY")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(0.15)))
                            .foregroundStyle(.green)
                    }
                }

                if model.isSettingUp {
                    if model.setupProgress > 0 {
                        ProgressView(value: model.setupProgress)
                            .progressViewStyle(.linear)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(model.setupMessage)
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                        .lineLimit(2)
                } else {
                    HStack(spacing: 10) {
                        Button {
                            model.setUpEverything()
                        } label: {
                            Label(model.catalogSetupNeeded ? "Set Up Everything" : "Repair / Re-check Setup", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                        Text("Runtime + Steam + DXMT, no manual drivers.")
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                }

                if let error = model.setupError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.subtle)
            TextField("Search the tested catalog", text: $model.catalogSearch)
                .textFieldStyle(.plain)
            if !model.catalogSearch.isEmpty {
                Button { model.catalogSearch = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.subtle)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
    }

    private func gameCard(_ game: CatalogGame) -> some View {
        let installed = model.catalogGameInstalled(game)
        return Card {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(game.title).font(.system(.headline, design: .rounded))
                            Text("appid \(game.steamAppID)")
                                .font(.caption2)
                                .foregroundStyle(Theme.subtle)
                        }
                        Text(game.summary)
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    Text(game.renderer)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accent.opacity(0.12)))
                        .foregroundStyle(Theme.accent)
                }

                Text(game.notes)
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)

                HStack(spacing: 10) {
                    if installed {
                        Button {
                            model.playCatalogGame(game)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                    } else {
                        Button {
                            model.openSteamPage(game)
                        } label: {
                            Label("Install in Steam", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                    }
                    if game.engine == .metal && !model.steamUsesMetalEngine {
                        Label("Needs the Metal Engine", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                }
            }
        }
    }
}
