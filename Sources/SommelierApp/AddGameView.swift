import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SommelierKit

enum AddGameMode: String, CaseIterable, Identifiable {
    case steam
    case file

    var id: String { rawValue }
    var title: String { self == .steam ? "From Steam" : "Choose .exe" }
}

/// Local form state. `@State` is a macro in the current SDK, and the macro
/// plugin only ships with full Xcode; `@StateObject` keeps the app buildable
/// with the Command Line Tools alone.
final class AddGameForm: ObservableObject {
    @Published var mode: AddGameMode = .steam
    @Published var name = ""
    @Published var executable: URL?
    @Published var runtimeID = ""
    @Published var recipeID = ""
    @Published var renderer: Renderer = .auto
    @Published var source: GameSource = .manual
    @Published var appID: String?
    @Published var selectedGameID: String?
    @Published var chosenExecutablePath = ""
}

struct AddGameView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @StateObject private var form = AddGameForm()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(alignment: .top, spacing: 0) {
                leftPane
                    .frame(width: 330)
                    .background(Theme.sidebar)
                Divider()
                rightPane
            }
            Divider()
            footer
        }
        .frame(width: 780, height: 560)
        .onAppear(perform: prepare)
        .onChange(of: model.scannedGames) { _, games in
            if form.mode == .steam, form.selectedGameID == nil {
                selectDefaultGame(in: games)
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Add a game")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                Text("Every game gets its own Windows bottle.")
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
            }
            Spacer()
            Picker("", selection: $form.mode) {
                ForEach(AddGameMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            .onChange(of: form.mode) { _, _ in
                if form.mode == .steam { selectDefaultGame(in: model.scannedGames) }
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private var leftPane: some View {
        switch form.mode {
        case .steam:
            steamList
        case .file:
            filePane
        }
    }

    private var steamList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Steam library")
                    .font(.caption.weight(.semibold))
                Spacer()
                if model.isScanning {
                    ProgressView().controlSize(.mini)
                } else {
                    Button {
                        model.scanGames()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            if model.scannedGames.isEmpty {
                VStack(spacing: 6) {
                    Text(model.isScanning ? "Scanning…" : "No games found.")
                        .font(.caption)
                        .foregroundStyle(Theme.subtle)
                    Text("Use “Choose .exe” for itch.io, GOG or a manual download.")
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                Spacer()
            } else {
                List(selection: $form.selectedGameID) {
                    ForEach(model.scannedGames) { game in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(game.name)
                                .font(.callout)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                if game.hasNativeMacVersion {
                                    Text("native macOS build")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.green)
                                }
                                Text("\(game.executables.count) exe")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Theme.subtle)
                            }
                        }
                        .tag(game.id)
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .onChange(of: form.selectedGameID) { _, newValue in
                    guard let game = model.scannedGames.first(where: { $0.id == newValue }) else { return }
                    apply(game)
                }
            }
        }
    }

    private var filePane: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Windows executable")
                .font(.caption.weight(.semibold))
            Button {
                chooseExecutable()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text("Choose a .exe")
                        .font(.callout.weight(.medium))
                    Text("The game's launcher or main executable")
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(RoundedRectangle(cornerRadius: 10).strokeBorder(
                    Color.primary.opacity(0.15),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                ))
            }
            .buttonStyle(.plain)

            if let executable = form.executable {
                Text(executable.path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.subtle)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
        }
        .padding(16)
    }

    private var rightPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                field("Name") {
                    TextField("Game name", text: $form.name)
                        .textFieldStyle(.roundedBorder)
                }

                if let game = selectedSteamGame {
                    if game.hasNativeMacVersion {
                        Label("This game ships a native macOS build. Wine is usually unnecessary.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if game.executables.count > 1 {
                        field("Executable") {
                            Picker("", selection: $form.chosenExecutablePath) {
                                ForEach(game.executables, id: \.self) { path in
                                    Text(URL(fileURLWithPath: path).lastPathComponent).tag(path)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: form.chosenExecutablePath) { _, newValue in
                                form.executable = URL(fileURLWithPath: newValue)
                            }
                        }
                    }
                }

                field("Wine runtime") {
                    Picker("", selection: $form.runtimeID) {
                        ForEach(model.runtimes) { runtime in
                            Text("\(runtime.displayName) · \(runtime.arch.rawValue)").tag(runtime.id)
                        }
                    }
                    .labelsHidden()
                }

                field("Recipe") {
                    Picker("", selection: $form.recipeID) {
                        Text("None").tag("")
                        ForEach(model.recipes) { recipe in
                            Text("\(recipe.title) — \(recipe.status.displayName)").tag(recipe.id)
                        }
                    }
                    .labelsHidden()
                }

                field("Renderer") {
                    Picker("", selection: $form.renderer) {
                        ForEach(Renderer.allCases, id: \.self) { renderer in
                            Text(renderer.displayName).tag(renderer)
                        }
                    }
                    .labelsHidden()
                }

                Text(form.renderer.explanation)
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)

                if model.runtimes.isEmpty {
                    Label("Install a runtime first, in the Runtimes tab.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(18)
        }
    }

    private var footer: some View {
        HStack {
            Text(form.executable == nil ? "Select an executable to continue." : form.name)
                .font(.caption)
                .foregroundStyle(Theme.subtle)
                .lineLimit(1)
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Create bottle") {
                guard let executable = form.executable else { return }
                model.createBottle(
                    name: form.name,
                    executable: executable,
                    runtimeID: form.runtimeID,
                    recipeID: form.recipeID.isEmpty ? nil : form.recipeID,
                    renderer: form.renderer,
                    source: form.source,
                    appID: form.appID
                )
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(!canCreate)
        }
        .padding(14)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.subtle)
            content()
        }
    }

    private var selectedSteamGame: ScannedGame? {
        model.scannedGames.first { $0.id == form.selectedGameID }
    }

    private var canCreate: Bool {
        form.executable != nil && !form.runtimeID.isEmpty
            && !form.name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func prepare() {
        if form.runtimeID.isEmpty {
            form.runtimeID = model.defaultRuntime?.id ?? ""
        }
        if model.scannedGames.isEmpty { model.scanGames() }
        selectDefaultGame(in: model.scannedGames)
    }

    private func selectDefaultGame(in games: [ScannedGame]) {
        guard form.mode == .steam, !games.isEmpty else { return }
        let preferred = games.first { !$0.hasNativeMacVersion && $0.primaryExecutable != nil } ?? games[0]
        if form.selectedGameID != preferred.id {
            form.selectedGameID = preferred.id
            apply(preferred)
        }
    }

    private func apply(_ game: ScannedGame) {
        guard let exe = game.primaryExecutable else { return }
        form.executable = URL(fileURLWithPath: exe)
        form.chosenExecutablePath = exe
        form.name = game.name
        form.source = game.source
        form.appID = game.appID
        if let match = model.recipeStore.match(gameName: game.name, appID: game.appID) {
            form.recipeID = match.id
        }
    }

    private func chooseExecutable() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Windows executable"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        form.executable = url
        form.source = .manual
        form.appID = nil
        if form.name.trimmingCharacters(in: .whitespaces).isEmpty {
            form.name = url.deletingPathExtension().lastPathComponent
        }
        if let match = model.recipeStore.match(gameName: form.name) {
            form.recipeID = match.id
        }
    }
}
