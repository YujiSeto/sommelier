import AppKit
import SwiftUI

import SommelierKit
struct LibraryView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.gameBottles.isEmpty && model.installedStoreGames.isEmpty {
            OnboardingView()
        } else {
            HStack(spacing: 0) {
                bottleList
                    .frame(width: 288)
                    .background(Theme.sidebar)
                Divider()
                detail
            }
        }
    }

    private var bottleList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Library")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                Spacer()
                Button {
                    model.scanGames()
                    model.showingAddGame = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("Add a game")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            List(selection: selection) {
                if !model.installedStoreGames.isEmpty {
                    Section("Steam") {
                        ForEach(model.installedStoreGames) { game in
                            StoreGameRow(game: game)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    }
                }
                if !model.gameBottles.isEmpty {
                    Section("Sommelier bottles") {
                        ForEach(model.gameBottles) { bottle in
                            BottleRow(bottle: bottle)
                                .tag(bottle.id)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let game = model.selectedStoreGame {
            StoreGameDetailView(game: game)
                .id(game.id)
        } else if let bottle = model.selectedBottle {
            BottleDetailView(bottle: bottle)
                .id(bottle.id)
        } else {
            EmptyState(
                icon: "gamecontroller",
                title: "Select a game",
                message: "Pick a Steam game for cover art and details, pick a bottle, or add a game with ⌘N."
            )
        }
    }

    private var selection: Binding<String?> {
        Binding(
            get: { model.selectedBottleID },
            set: { model.selectBottle($0) }
        )
    }
}

struct StoreGameRow: View {
    let game: StoreGame
    @EnvironmentObject var model: AppModel

    private var selected: Bool { model.selectedStoreGameID == game.id }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let iconURL = model.steamIconURL(for: game),
                   let icon = NSImage(contentsOf: iconURL) {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else {
                    AsyncImage(url: SteamArtwork.logo(appID: game.appID)) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            Image(systemName: "gamecontroller.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
            .padding(3)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent.opacity(0.13)))

            VStack(alignment: .leading, spacing: 2) {
                Text(game.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("Steam · appid \(game.appID)")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.subtle)
            }
            Spacer(minLength: 0)
            Button {
                model.playStoreGame(game)
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.borderless)
            .help("Play through Steam")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.13) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { model.selectStoreGame(game) }
    }
}

struct BottleRow: View {
    let bottle: Bottle
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accent.opacity(0.13))
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(bottle.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    StatusPill(status: bottle.compat)
                    Text(bottle.runtimeID.replacingOccurrences(of: "gcenx-wine-devel-", with: "Wine "))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.subtle)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if model.runningBottleID == bottle.id {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

struct OnboardingView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your wine cellar for Windows games")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Sommelier creates an isolated Windows environment for every game, applies the right graphics translation layer, and keeps the logs you need to fix what breaks.")
                        .font(.callout)
                        .foregroundStyle(Theme.subtle)
                        .frame(maxWidth: 620, alignment: .leading)
                }

                HStack(alignment: .top, spacing: 16) {
                    stepOne
                    stepTwo
                }

                if model.installingRuntimeID != nil {
                    Card("Installing Wine") {
                        ProgressView(value: model.installProgress)
                        Text(model.installMessage)
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                }

                Card("How it works") {
                    VStack(alignment: .leading, spacing: 8) {
                        bullet("Each game gets a bottle: its own Windows prefix, settings and logs.")
                        bullet("Direct3D 10/11 can be translated through DXVK → Vulkan → MoltenVK → Metal.")
                        bullet("WineD3D (OpenGL) is the compatibility fallback when a game refuses DXVK.")
                        bullet("Compatibility fixes are applied automatically; you never manage recipes.")
                    }
                }

                Text("Sommelier never bundles Wine or games. Wine is LGPL-2.1+ and downloaded from its upstream builds.")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
            }
            .padding(34)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var stepOne: some View {
        Card("1 · Install a Wine runtime") {
            if let runtime = model.runtimes.first {
                Label(runtime.displayName, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
                Text(runtime.arch.displayName)
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
            } else {
                Text("A free, open-source Wine 11 build with MoltenVK. About 226 MB, downloaded once.")
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
                Button {
                    model.installLatestRuntime()
                } label: {
                    Label("Install Wine", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.installingRuntimeID != nil)
            }
        }
    }

    private var stepTwo: some View {
        Card("2 · Add your first game") {
            Text("Point Sommelier at a Windows .exe — from Steam, itch.io, GOG or a manual download.")
                .font(.caption)
                .foregroundStyle(Theme.subtle)
            Button {
                model.scanGames()
                model.showingAddGame = true
            } label: {
                Label("Add Game", systemImage: "plus.circle")
            }
            .buttonStyle(.bordered)
            .disabled(model.runtimes.isEmpty)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 4))
                .padding(.top, 6)
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
