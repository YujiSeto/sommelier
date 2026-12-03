import SwiftUI

import SommelierKit
struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            UpdateBanner()
            NavigationSplitView {
                SidebarView()
                    .navigationSplitViewColumnWidth(min: 196, ideal: 210, max: 280)
            } detail: {
                content
            }
            .navigationSplitViewStyle(.balanced)
        }
        .sheet(isPresented: $model.showingAddGame) {
            AddGameView()
                .environmentObject(model)
        }
        .alert("Sommelier", isPresented: errorBinding) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear {
            model.refresh()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .library:
            LibraryView()
        case .catalog:
            CatalogView()
        case .stores:
            StoresView()
        case .runtimes:
            RuntimesView()
        case .recipes:
            RecipesView()
        case .doctor:
            DoctorView()
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }
}

struct SidebarView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                Image(systemName: "wineglass.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Sommelier")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                    Text("Windows games on Apple Silicon")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.subtle)
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 14)

            ForEach(AppModel.Section.allCases.filter { $0 != .recipes }) { section in
                Button {
                    model.section = section
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: section.icon)
                            .frame(width: 18)
                        Text(section.title)
                            .font(.callout.weight(model.section == section ? .semibold : .regular))
                        Spacer()
                        if section == .library {
                            let count = model.gameBottles.count + model.installedStoreGames.count
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                    .background(RowBackground(selected: model.section == section))
                    .foregroundStyle(model.section == section ? Theme.accent : Color.primary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if let runningID = model.runningBottleID,
               let bottle = model.bottles.first(where: { $0.id == runningID }) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Running \(bottle.name)")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                    Button("Stop") { model.stop() }
                        .font(.caption)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.red)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(0.08)))
                .padding(.bottom, 6)
            }

            if !model.statusMessage.isEmpty {
                Text(model.statusMessage)
                    .font(.caption2)
                    .foregroundStyle(Theme.subtle)
                    .lineLimit(2)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }

            Link(destination: URL(string: "https://yujiseto.github.io/en/")!) {
                HStack(spacing: 6) {
                    Image(systemName: "person.crop.circle")
                    Text("Developed by YujiSeto")
                        .font(.system(size: 9.5, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.subtle)
                .padding(.horizontal, 8)
                .padding(.top, 2)
            }
            .buttonStyle(.plain)

            Link(destination: URL(string: "https://yujiseto.github.io/sommelier/")!) {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                    Text("Sommelier website")
                        .font(.system(size: 9.5, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.subtle)
                .padding(.horizontal, 8)
                .padding(.bottom, 5)
            }
            .buttonStyle(.plain)

            Text("v\(model.appVersion)")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.subtle.opacity(0.7))
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 8)
        .background(Theme.sidebar)
    }
}
