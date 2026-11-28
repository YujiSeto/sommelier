import AppKit
import SwiftUI

import SommelierKit
struct RuntimesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Runtimes")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        Text("A runtime is the Wine build that runs your Windows games.")
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    Button {
                        chooseLocalRuntime()
                    } label: {
                        Label("Add local runtime…", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                }

                if model.installingRuntimeID != nil {
                    Card("Installing") {
                        ProgressView(value: model.installProgress)
                        Text(model.installMessage)
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                }

                Card("Installed") {
                    if model.runtimes.isEmpty {
                        Text("No runtimes yet. Install the free Wine build below.")
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    } else {
                        ForEach(model.runtimes) { runtime in
                            runtimeRow(runtime)
                            if runtime.id != model.runtimes.last?.id { Divider() }
                        }
                    }
                }

                Card("Available") {
                    ForEach(RuntimeCatalog.all) { catalog in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(catalog.displayName)
                                    .font(.callout.weight(.medium))
                                Text(catalog.summary)
                                    .font(.caption)
                                    .foregroundStyle(Theme.subtle)
                                Text("\(catalog.sizeMB) MB · \(catalog.license) · \(catalog.sha256.prefix(12))…")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.subtle)
                            }
                            Spacer()
                            if model.runtimes.contains(where: { $0.id == catalog.id }) {
                                Label("Installed", systemImage: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            } else {
                                Button("Install") {
                                    model.installRuntime(catalog)
                                }
                                .buttonStyle(.borderedProminent)
                                .font(.caption)
                                .disabled(model.installingRuntimeID != nil)
                            }
                        }
                    }
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Latest development build")
                                .font(.callout.weight(.medium))
                            Text("Resolves the newest Gcenx Wine release from GitHub and verifies its SHA-256.")
                                .font(.caption)
                                .foregroundStyle(Theme.subtle)
                        }
                        Spacer()
                        Button("Install latest") {
                            model.installLatestRuntime()
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                        .disabled(model.installingRuntimeID != nil)
                    }
                }

                Card("Game Porting Toolkit and CrossOver") {
                    Text("Sommelier never redistributes Apple's Game Porting Toolkit or CrossOver. If you already installed either, point Sommelier at its Wine binary to use it as a runtime.")
                        .font(.caption)
                        .foregroundStyle(Theme.subtle)
                    Button("Add local runtime…") { chooseLocalRuntime() }
                        .buttonStyle(.link)
                        .font(.caption)
                }

                Text("Runtimes live in \(AppPaths.runtimes.path)")
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
            }
            .padding(26)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func runtimeRow(_ runtime: WineRuntime) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .foregroundStyle(Theme.accent)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(runtime.displayName).font(.callout.weight(.medium))
                    Text(runtime.arch.rawValue)
                        .font(.system(size: 9))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Text(runtime.version)
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
                Text(runtime.installPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.subtle)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Reveal") {
                model.reveal(runtime.installURL)
            }
            .buttonStyle(.link)
            .font(.caption)
            Button(role: .destructive) {
                model.removeRuntime(runtime)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .help("Remove this runtime")
        }
    }

    private func chooseLocalRuntime() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Wine installation"
        panel.message = "Select a Wine .app bundle or a folder containing bin/wine."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.addLocalRuntime(url: url)
    }
}
