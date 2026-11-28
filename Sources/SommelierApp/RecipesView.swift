import AppKit
import SwiftUI

import SommelierKit
struct RecipesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if !model.recipeIssues.isEmpty {
                    Card("Recipe problems") {
                        ForEach(model.recipeIssues, id: \.self) { issue in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(issue.url.lastPathComponent)
                                    .font(.caption.weight(.medium))
                                Text(issue.message)
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }

                if model.recipes.isEmpty {
                    Card {
                        Text("No recipes found. Bundled recipes live in Resources/recipes.")
                            .font(.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                } else {
                    ForEach(model.recipes) { recipe in
                        recipeCard(recipe)
                    }
                }

                footer
            }
            .padding(26)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Recipes")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text("Shareable JSON profiles that record the fixes a game needs.")
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
            }
            Spacer()
            Button {
                model.refresh()
            } label: {
                Label("Reload", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
    }

    private func recipeCard(_ recipe: Recipe) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(recipe.title)
                        .font(.system(.headline, design: .rounded))
                    StatusPill(status: recipe.status)
                    Spacer()
                    Text(recipe.id)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.subtle)
                }

                if let summary = recipe.summary {
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    if let engine = recipe.engine {
                        Label(engine, systemImage: "gearshape.2")
                    }
                    if let appID = recipe.steamAppID {
                        Label("Steam \(appID)", systemImage: "number")
                    }
                    if let author = recipe.author {
                        Label(author, systemImage: "person")
                    }
                }
                .font(.caption2)
                .foregroundStyle(Theme.subtle)

                if !recipe.steps.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(recipe.steps.enumerated()), id: \.offset) { _, step in
                            HStack(spacing: 6) {
                                Image(systemName: "wrench.and.screwdriver")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Theme.accent)
                                Text(step.summary).font(.caption)
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                if let notes = recipe.notes {
                    Text(notes)
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                }

                if let tested = recipe.testedOn, !tested.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Test reports").font(.caption2.weight(.semibold))
                        ForEach(Array(tested.enumerated()), id: \.offset) { _, report in
                            Text("\(report.chip ?? "?") · macOS \(report.macOS ?? "?") · \(report.runtime ?? "?") · \(report.result.displayName)")
                                .font(.caption2)
                                .foregroundStyle(Theme.subtle)
                        }
                    }
                }

                if let sources = recipe.sources, !sources.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(sources, id: \.self) { source in
                            if let url = URL(string: source) {
                                Link(destination: url) {
                                    Label("Reference", systemImage: "arrow.up.right.square")
                                        .font(.caption2)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        Card("Contribute a recipe") {
            Text("Recipes are plain JSON. To share a fix with friends, add a file to Resources/recipes and open a pull request — or drop it into your user folder to override a bundled recipe.")
                .font(.caption)
                .foregroundStyle(Theme.subtle)
            HStack(spacing: 12) {
                Button("Open user recipes folder") {
                    try? FileManager.default.createDirectory(at: AppPaths.userRecipes, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppPaths.userRecipes)
                }
                Button("Reveal bundled recipes") {
                    if let bundled = AppPaths.recipeSearchPaths.first(where: {
                        FileManager.default.fileExists(atPath: $0.path)
                    }) {
                        NSWorkspace.shared.open(bundled)
                    }
                }
            }
            .buttonStyle(.link)
            .font(.caption)
        }
    }
}
