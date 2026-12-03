import AppKit
import SwiftUI

@main
struct SommelierApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
            CommandGroup(replacing: .help) {
                Button("Sommelier Website") {
                    NSWorkspace.shared.open(URL(string: "https://yujiseto.github.io/sommelier/")!)
                }
                Button("Developed by YujiSeto") {
                    NSWorkspace.shared.open(URL(string: "https://yujiseto.github.io/en/")!)
                }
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


/// The app is a single-window launcher: closing it must also close the Wine
/// store client, otherwise Steam's `wineserver` session (and its Dock icon)
/// survives after Sommelier is gone.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdownForQuit()
    }
}
