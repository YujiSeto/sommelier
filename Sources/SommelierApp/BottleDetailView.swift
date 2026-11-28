import SwiftUI

import SommelierKit
struct BottleDetailView: View {
    let bottle: Bottle
    @EnvironmentObject var model: AppModel

    @StateObject private var form = BottleDetailForm()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                launchCard
                compatibilityCard
                environmentCard
                logCard
                dangerCard
            }
            .padding(24)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: syncFields)
        .onChange(of: bottle.id) { _, _ in syncFields() }
        .confirmationDialog(
            "Delete \(bottle.name)?",
            isPresented: $form.showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete bottle and prefix", role: .destructive) {
                model.deleteBottle(bottle)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the Windows prefix, the bottle and its logs. The game files are untouched.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    Text(bottle.name)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .lineLimit(2)
                    StatusPill(status: bottle.compat)
                }
                Text(bottle.game.executablePath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.subtle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                HStack(spacing: 14) {
                    Label(bottle.game.source.displayName, systemImage: "shippingbox")
                    if let last = bottle.lastPlayedAt {
                        Label(Self.relative(last), systemImage: "clock")
                    }
                    Label(model.isDXVKInstalled(bottle) ? "DXVK ready" : "DXVK not installed",
                          systemImage: model.isDXVKInstalled(bottle) ? "bolt.fill" : "bolt.slash")
                        .foregroundStyle(model.isDXVKInstalled(bottle) ? .green : Theme.subtle)
                }
                .font(.caption)
                .foregroundStyle(Theme.subtle)
            }
            Spacer(minLength: 12)
            playButton
        }
    }

    @ViewBuilder
    private var playButton: some View {
        if model.isRunningSelected {
            Button {
                model.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .frame(width: 96)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
        } else {
            Button {
                model.play(bottle)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .frame(width: 96)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canPlay)
            .help(canPlay ? "Launch this game" : "Install a runtime and stop any running game first")
        }
    }

    private var canPlay: Bool {
        model.runtime(for: bottle) != nil && model.runningBottleID == nil && !model.isBusy
    }

    // MARK: - Launch

    private var launchCard: some View {
        Card("Launch") {
            if model.runtime(for: bottle) == nil {
                Label("This bottle's runtime is missing. Pick another runtime or reinstall it.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            InfoRow(label: "Prefix", value: bottle.prefixURL.path, mono: true)
            HStack(spacing: 8) {
                Button("Reveal prefix") { model.reveal(bottle.prefixURL) }
                Button("Reveal game folder") {
                    model.reveal(bottle.game.resolvedWorkingDirectory)
                }
                Button("Logs") { model.openLogFolder(for: bottle) }
            }
            .buttonStyle(.link)
            .font(.caption)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Game arguments")
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
                HStack {
                    TextField("-windowed -novsync", text: $form.argumentsText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                    Button("Save") {
                        model.setArguments(form.argumentsText, for: bottle)
                        model.statusMessage = "Arguments saved"
                    }
                    .font(.caption)
                }
            }

            if let status = model.lastExitStatus, model.runningBottleID == nil {
                Text(status == 0 ? "Last launch exited normally." : "Last launch exited with status \(status). Check the log below.")
                    .font(.caption)
                    .foregroundStyle(status == 0 ? .green : .orange)
            }
        }
    }

    // MARK: - Compatibility

    private var compatibilityCard: some View {
        Card("Compatibility") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Text("Runtime").font(.caption).foregroundStyle(Theme.subtle)
                    Picker("Runtime", selection: runtimeBinding) {
                        ForEach(model.runtimes) { runtime in
                            Text("\(runtime.displayName) · \(runtime.arch.rawValue)").tag(runtime.id)
                        }
                        if model.runtime(for: bottle) == nil {
                            Text("Missing: \(bottle.runtimeID)").tag(bottle.runtimeID)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Recipe").font(.caption).foregroundStyle(Theme.subtle)
                    Picker("Recipe", selection: recipeBinding) {
                        Text("None").tag("")
                        ForEach(model.recipes) { recipe in
                            Text("\(recipe.title) — \(recipe.status.displayName)").tag(recipe.id)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Renderer").font(.caption).foregroundStyle(Theme.subtle)
                    Picker("Renderer", selection: rendererBinding) {
                        ForEach(Renderer.allCases, id: \.self) { renderer in
                            Text(renderer.displayName).tag(renderer)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Status").font(.caption).foregroundStyle(Theme.subtle)
                    Picker("Status", selection: compatBinding) {
                        ForEach(CompatStatus.allCases, id: \.self) { status in
                            Text(status.displayName).tag(status)
                        }
                    }
                    .labelsHidden()
                }
            }

            Text(bottle.renderer.explanation)
                .font(.caption)
                .foregroundStyle(Theme.subtle)

            Divider()

            if model.isDXVKInstalled(bottle) {
                HStack(spacing: 8) {
                    Label("DXVK 1.10.3 installed in this prefix", systemImage: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Spacer()
                    Button("Reinstall DXVK") { model.installDXVK(for: bottle) }
                        .font(.caption)
                        .disabled(model.installingDXVKFor != nil)
                }
            } else {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("DXVK is not installed")
                            .font(.caption.weight(.medium))
                        Text("Direct3D 10/11 over Vulkan/Metal. The biggest speed-up for most indie games.")
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    Button("Install DXVK") { model.installDXVK(for: bottle) }
                        .buttonStyle(.bordered)
                        .font(.caption)
                        .disabled(model.installingDXVKFor != nil)
                }
            }

            if model.installingDXVKFor == bottle.id {
                ProgressView(value: model.installProgress)
                Text(model.installMessage).font(.caption2).foregroundStyle(Theme.subtle)
            }

            if let recipe = model.recipe(for: bottle) {
                Divider()
                recipeDetails(recipe)
            }
        }
    }

    @ViewBuilder
    private func recipeDetails(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(recipe.title).font(.caption.weight(.semibold))
                StatusPill(status: recipe.status)
            }
            if let summary = recipe.summary {
                Text(summary).font(.caption).foregroundStyle(Theme.subtle)
            }
            ForEach(Array(recipe.steps.enumerated()), id: \.offset) { _, step in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: bottle.appliedSteps.contains(step.stepID) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 9))
                        .foregroundStyle(bottle.appliedSteps.contains(step.stepID) ? .green : Theme.subtle)
                        .padding(.top, 2)
                    Text(step.summary).font(.caption2)
                }
            }
            if let notes = recipe.notes {
                Text(notes)
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
            }
            if let sources = recipe.sources, !sources.isEmpty {
                HStack(spacing: 10) {
                    ForEach(sources, id: \.self) { source in
                        if let url = URL(string: source) {
                            Link("Source", destination: url).font(.caption2)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Environment

    private var environmentCard: some View {
        Card("Advanced") {
            Text("DLL overrides and Wine environment variables. One KEY=value per line.")
                .font(.caption)
                .foregroundStyle(Theme.subtle)

            HStack(alignment: .top, spacing: 14) {
                editorColumn(title: "DLL overrides", placeholder: "d3d11=native,builtin", text: $form.overridesText)
                editorColumn(title: "Environment", placeholder: "DXVK_HUD=fps", text: $form.environmentText)
            }

            HStack {
                Button("Save advanced settings") {
                    model.setDLLOverrides(form.overridesText, for: bottle)
                    model.setEnvironment(form.environmentText, for: bottle)
                    model.statusMessage = "Advanced settings saved"
                }
                .buttonStyle(.bordered)
                .font(.caption)
                Spacer()
                Text("WINEPREFIX and WINEDLLOVERRIDES are managed by Sommelier.")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
            }
        }
    }

    private func editorColumn(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(Theme.subtle)
            TextEditor(text: text)
                .font(.system(size: 10, design: .monospaced))
                .frame(height: 78)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.1)))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Log

    private var logCard: some View {
        Card("Log") {
            HStack {
                Text(model.logText.isEmpty ? "No output yet — press Play." : "\(model.logText.count) characters")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
                Spacer()
                Button {
                    if let id = model.selectedBottleID {
                        model.logText = LogStore.latestText(bottleID: id)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Reload the newest log")
                Button {
                    model.openLogFolder(for: bottle)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Show logs in Finder")
            }

            ScrollViewReader { proxy in
                ScrollView {
                    Text(model.logText.isEmpty ? " " : model.logText)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .id("log-end")
                }
                .frame(height: 240)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08)))
                .onChange(of: model.logText) { _, _ in
                    proxy.scrollTo("log-end", anchor: .bottom)
                }
            }
        }
    }

    // MARK: - Danger

    private var dangerCard: some View {
        Card("Bottle") {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Delete this bottle").font(.caption.weight(.medium))
                    Text("Removes the Windows prefix and logs. Game files stay on disk.")
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                }
                Spacer()
                Button("Delete…", role: .destructive) {
                    form.showDeleteConfirmation = true
                }
                .font(.caption)
            }
        }
    }

    // MARK: - Bindings

    private var runtimeBinding: Binding<String> {
        Binding(
            get: { bottle.runtimeID },
            set: { model.setRuntime($0, for: bottle) }
        )
    }

    private var recipeBinding: Binding<String> {
        Binding(
            get: { bottle.recipeID ?? "" },
            set: { model.setRecipe($0.isEmpty ? nil : $0, for: bottle) }
        )
    }

    private var rendererBinding: Binding<Renderer> {
        Binding(
            get: { bottle.renderer },
            set: { model.setRenderer($0, for: bottle) }
        )
    }

    private var compatBinding: Binding<CompatStatus> {
        Binding(
            get: { bottle.compat },
            set: { model.setCompatibility($0, for: bottle) }
        )
    }

    // MARK: - Helpers

    private func syncFields() {
        form.sync(bottle)
    }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}


/// Local editor state, kept in an ObservableObject because `@State` requires
/// the SwiftUI macro plugin that only ships with a full Xcode installation.
final class BottleDetailForm: ObservableObject {
    @Published var argumentsText = ""
    @Published var environmentText = ""
    @Published var overridesText = ""
    @Published var showDeleteConfirmation = false

    func sync(_ bottle: Bottle) {
        argumentsText = bottle.game.arguments.joined(separator: " ")
        environmentText = AppModel.formatKeyValues(bottle.environment)
        overridesText = AppModel.formatKeyValues(bottle.dllOverrides)
    }
}
