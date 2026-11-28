import AppKit
import SwiftUI

@main
struct SommelierApplication: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Sommelier") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1060, minHeight: 680)
                .tint(Theme.accent)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    model.checkForUpdates(force: true)
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                Divider()
            }
            CommandGroup(replacing: .newItem) {
                Button("Add Game…") {
                    model.showingAddGame = true
                }
                .keyboardShortcut("n", modifiers: [.command])
            }
            CommandMenu("Game") {
                Button("Play") {
                    if let bottle = model.selectedBottle { model.play(bottle) }
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(model.selectedBottle == nil || model.isRunningSelected)

                Button("Stop") {
                    model.stop()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(model.runningBottleID == nil)

                Divider()

                Button("Reveal Logs") {
                    if let bottle = model.selectedBottle { model.openLogFolder(for: bottle) }
                }
                .disabled(model.selectedBottle == nil)

                Button("Reveal Windows Prefix") {
                    if let bottle = model.selectedBottle {
                        model.reveal(bottle.prefixURL)
                    }
                }
                .disabled(model.selectedBottle == nil)
            }
        }
    }
}
