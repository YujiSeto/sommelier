import SwiftUI
import SommelierKit

struct StoresView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                steamCard
                if model.steamBottle != nil {
                    metalEngineCard
                }
                plannedStores
                howItWorks
            }
            .padding(26)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { model.refreshStoreGames() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Stores")
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text("Run the Windows store client itself, so the store downloads the Windows build.")
                .font(.caption)
                .foregroundStyle(Theme.subtle)
        }
    }

    private var steamCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Steam").font(.system(.headline, design: .rounded))
                            Text("READY")
                                .font(.system(size: 8, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.green.opacity(0.15)))
                                .foregroundStyle(.green)
                        }
                        Text(StoreCatalog.steam.tagline)
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                }

                if let bottle = model.steamBottle {
                    installedContent(bottle: bottle)
                } else if model.installingStore == .steam {
                    installProgress
                } else {
                    Text("Sommelier installs the Steam Windows client into its own bottle, applies a small CEF shim so the UI renders under Wine, and then gets out of the way. You sign in and install games inside Steam.")
                        .font(.caption)
                        .foregroundStyle(Theme.subtle)
                    HStack(spacing: 10) {
                        Button {
                            model.installSteam()
                        } label: {
                            Label("Install Steam", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.installingStore != nil)

                        Text("~2 GB client download after the 2.4 MB installer")
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                    if model.runtimes.isEmpty {
                        Label("Install a Wine runtime first, in the Runtimes tab.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }


    private var metalEngineCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "memorychip.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Graphics engine")
                            .font(.system(.headline, design: .rounded))
                        Text("Direct3D 11 → Metal for Unity 6 games such as R.E.P.O.")
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    if model.metalEngineInstalled {
                        Text(model.steamUsesMetalEngine ? "DXMT ACTIVE" : "INSTALLED")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(0.15)))
                            .foregroundStyle(.green)
                    }
                }

                if model.metalEngineInstalled {
                    if model.steamUsesMetalEngine {
                        Text("Steam is set to DXMT. If you changed engines while Steam was open, restart it once so the game inherits DXMT.")
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                        HStack(spacing: 10) {
                            Button {
                                model.restartSteam()
                            } label: {
                                Label("Restart Steam", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)
                            Text("Then launch the game from Steam.")
                                .font(.caption2)
                                .foregroundStyle(Theme.subtle)
                        }
                    } else {
                        Text("The Metal engine is installed but the Steam bottle is still on the standard Wine engine. Switch it for Direct3D 11.1 games.")
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                        Button {
                            model.useMetalEngine()
                        } label: {
                            Label("Use Metal Engine (DXMT)", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                    }
                } else {
                    Text("R.E.P.O. and other Unity 6 games ask for Direct3D 11.1. DXVK cannot provide that on MoltenVK; this one-time 280 MB download installs the patched Wine + DXMT engine that can. Steam, your games and saves stay where they are.")
                        .font(.caption)
                        .foregroundStyle(Theme.subtle)
                    HStack(spacing: 10) {
                        Button {
                            model.installMetalEngine()
                        } label: {
                            Label("Install Metal Engine (≈280 MB)", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                        .disabled(model.installingMetalEngine)
                        Text("One time; no second Steam.")
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                }

                if model.installingMetalEngine {
                    if let fraction = model.metalEngineProgress {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(model.metalEngineMessage)
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                        .lineLimit(2)
                } else if !model.metalEngineMessage.isEmpty {
                    Text(model.metalEngineMessage)
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                }
            }
        }
    }

    private func installedContent(bottle: Bottle) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label("Installed in bottle [\(bottle.id)]", systemImage: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                Spacer()
                if model.runningBottleID == bottle.id {
                    ProgressView().controlSize(.mini)
                    Button("Stop") { model.stop() }
                        .font(.caption)
                } else {
                    Button("Open Steam") { model.openSteam() }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                }
                Button("Restart Steam") { model.restartSteam() }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .help("Use this if the Steam window is hidden or will not come back")
                Button("Repair UI") { model.repairSteam() }
                    .font(.caption)
                    .buttonStyle(.bordered)
            }

            Text("Steam opens in its own window. Sign in there — Sommelier never sees your password or Steam Guard code.")
                .font(.caption2)
                .foregroundStyle(Theme.subtle)

            Text("Use “Open Steam” here. Double-clicking Steam.exe in Finder shows a macOS “not compatible” error because it is a Windows program. If the Steam window disappears, press Restart Steam.")
                .font(.caption2)
                .foregroundStyle(.orange.opacity(0.9))

            HStack(spacing: 8) {
                Image(systemName: model.microphoneStatus == .authorized ? "mic.fill" : "mic.slash.fill")
                    .foregroundStyle(model.microphoneStatus == .authorized ? .green : .orange)
                Text(model.microphoneStatusText)
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
                Spacer()
                if model.microphoneStatus == .authorized {
                    Text("Allowed")
                        .font(.caption2)
                        .foregroundStyle(.green)
                } else if model.microphoneStatus == .notDetermined {
                    Button("Allow Microphone") { model.requestMicrophoneAccess() }
                        .font(.caption)
                        .buttonStyle(.bordered)
                } else {
                    Button("Open Microphone Settings") { model.requestMicrophoneAccess() }
                        .font(.caption)
                        .buttonStyle(.bordered)
                }
            }

            Text("After allowing the microphone, press Restart Steam so the game inherits the permission. In R.E.P.O., enable Voice Chat and set Display Mode to Fullscreen in its own settings (native 1800×1169).")
                .font(.caption2)
                .foregroundStyle(Theme.subtle)

            Divider()

            HStack {
                Text("Games installed by Steam")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(model.storeGames.count)")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
                Button {
                    model.refreshStoreGames()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Rescan Steam's manifests")
            }

            if model.storeGames.isEmpty {
                Text("No games yet. After signing in, install a game from Steam's library; it will appear here with a Play button.")
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
            } else {
                VStack(spacing: 8) {
                    ForEach(model.storeGames) { game in
                        storeGameRow(game, bottle: bottle)
                    }
                }
            }
        }
    }

    private func storeGameRow(_ game: StoreGame, bottle: Bottle) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 12))
                .foregroundStyle(game.isInstalled ? Theme.accent : Theme.subtle)
            VStack(alignment: .leading, spacing: 1) {
                Text(game.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("appid \(game.appID) · \(game.isInstalled ? "installed" : "not installed")")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.subtle)
            }
            Spacer()
            Button("Reveal") {
                model.reveal(URL(fileURLWithPath: game.installDirectory))
            }
            .buttonStyle(.link)
            .font(.caption2)
            Button("Play") {
                model.playStoreGame(game)
            }
            .buttonStyle(.bordered)
            .font(.caption)
            .disabled(!game.isInstalled)
        }
    }

    private var installProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let fraction = model.storeInstallFraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
            Text(model.storeInstallMessage.isEmpty ? "Installing Steam…" : model.storeInstallMessage)
                .font(.caption)
                .foregroundStyle(Theme.subtle)
                .lineLimit(3)
        }
    }

    private var plannedStores: some View {
        Card("Next stores") {
            ForEach(StoreCatalog.all.filter { $0.support == .planned }) { definition in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: definition.kind.symbol)
                        .foregroundStyle(Theme.subtle)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(definition.kind.displayName).font(.caption.weight(.semibold))
                            Text("PLANNED")
                                .font(.system(size: 8, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                                .foregroundStyle(Theme.subtle)
                        }
                        Text(definition.notes)
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                }
                .padding(.vertical, 2)
            }
            Text("The store-bottle machinery is shared; Steam is the first one because its 2026 CEF client needs a known shim. Epic, GOG and Amazon come next, each with its own launcher quirks.")
                .font(.caption2)
                .foregroundStyle(Theme.subtle)
        }
    }

    private var howItWorks: some View {
        Card("Why a Windows store client?") {
            VStack(alignment: .leading, spacing: 7) {
                bullet("The macOS Steam client only offers macOS builds. It will never launch a Windows-only game, and there is no setting that changes that.")
                bullet("Inside a Windows bottle, Steam sees a Windows PC, so its store, downloads, updates and Steam API all behave normally.")
                bullet("Games install under the bottle's C:\\Program Files (x86)\\Steam\\steamapps; Sommelier reads Steam's manifests to show them here.")
                bullet("The small CEF shim is open source (MIT), checksum-verified, and only adds --disable-gpu --single-process to Steam's own web helper.")
                bullet("Kernel anti-cheat (EAC/BattlEye) still does not work; that is a Windows-kernel limitation, not a Sommelier bug.")
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "circle.fill")
                .font(.system(size: 3.5))
                .padding(.top, 5)
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
