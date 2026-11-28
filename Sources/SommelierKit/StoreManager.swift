import Foundation

/// A game that a store client has installed inside its bottle.
public struct StoreGame: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var store: StoreKind
    public var appID: String
    public var name: String
    public var installDirectory: String
    public var isInstalled: Bool

    public init(
        id: String,
        store: StoreKind,
        appID: String,
        name: String,
        installDirectory: String,
        isInstalled: Bool
    ) {
        self.id = id
        self.store = store
        self.appID = appID
        self.name = name
        self.installDirectory = installDirectory
        self.isInstalled = isInstalled
    }
}

public struct StoreInstallProgress: Sendable {
    public enum Phase: String, Sendable {
        case preparing
        case downloading
        case installing
        case firstRun
        case patching
        case finished
    }

    public var phase: Phase
    public var message: String
    public var fraction: Double?

    public init(phase: Phase, message: String, fraction: Double? = nil) {
        self.phase = phase
        self.message = message
        self.fraction = fraction
    }
}

/// Installs store clients into bottles, keeps their UI patches applied, and
/// launches the games the store installed.
///
/// Sommelier does not talk to store APIs and never handles store credentials.
/// The Windows client runs in the bottle, the user signs in there, and the store
/// downloads/updates the games itself.
public final class StoreManager {
    /// SHA-256 of the bundled `steamwebhelper.exe` shim (built from the MIT
    /// source next to it). The shim only forwards arguments to the real Valve
    /// binary and adds `--disable-gpu --single-process`, which is what makes
    /// Steam's CEF UI render under Wine.
    public static let steamWrapperSHA256 = "c4e9b727645ecd92820c81602be8bf6b8f594a439446339eb0f28b8a18615be3"
    /// Reopens/focuses Steam's main window even when the client is already
    /// running but its window was closed to the Windows tray.
    public static let steamOpenURL = "steam://open/main"
    public static let wrapperSizeCeiling = 500_000

    private let bottles: BottleStore
    private let runtimes: RuntimeManager
    private let runner: WineRunner

    /// Log file for the most recent store install, for support reports.
    public private(set) var lastInstallLogURL: URL?

    public init(
        bottles: BottleStore = BottleStore(),
        runtimes: RuntimeManager = RuntimeManager(),
        runner: WineRunner = WineRunner()
    ) {
        self.bottles = bottles
        self.runtimes = runtimes
        self.runner = runner
    }

    public func bottle(for kind: StoreKind) -> Bottle? {
        bottles.list().first { $0.store == kind }
    }

    public var steamBottle: Bottle? { bottle(for: .steam) }

    // MARK: - Install

    @discardableResult
    public func install(
        _ kind: StoreKind,
        runtime: WineRuntime,
        name: String? = nil,
        progress: ((StoreInstallProgress) -> Void)? = nil,
        log: ((String) -> Void)? = nil
    ) throws -> Bottle {
        let definition = StoreCatalog.definition(for: kind)
        guard definition.support == .supported else {
            throw SommelierError.io("\(definition.kind.displayName) support is planned but not implemented yet. Steam works today.")
        }
        guard let installerURL = definition.installerURL else {
            throw SommelierError.io("No installer URL is known for \(definition.kind.displayName) yet.")
        }

        let installLog = try? GameLog(bottleID: "store-install-\(kind.rawValue)", header: [
            "=== \(definition.kind.displayName) install \(Date()) ===",
            "Runtime: \(runtime.displayName) (\(runtime.version), \(runtime.arch.rawValue))",
            "Installer: \(definition.installerName)",
        ])
        lastInstallLogURL = installLog?.url
        func emit(_ line: String) {
            let text = line.hasSuffix("\n") ? line : line + "\n"
            installLog?.append(text)
            log?(line)
        }
        defer { installLog?.close() }

        progress?(StoreInstallProgress(phase: .preparing, message: "Preparing \(definition.kind.displayName)"))
        var bottle: Bottle
        if let existing = self.bottle(for: kind) {
            bottle = existing
        } else {
            bottle = try bottles.createStoreBottle(kind: kind, runtimeID: runtime.id, name: name)
        }
        try runner.ensurePrefix(bottle: bottle, runtime: runtime, log: emit)

        if kind == .steam {
            recoverIncompleteSteam(bottle: bottle, runtime: runtime, log: emit)
        }

        let installer = try downloadInstaller(definition, from: installerURL, progress: progress, log: emit)
        try runInstaller(definition, installer: installer, bottle: bottle, runtime: runtime, log: emit)

        let steamRoot = bottle.prefixURL.appendingPathComponent("drive_c/Program Files (x86)/Steam")
        let launcher = steamRoot.appendingPathComponent("Steam.exe")
        guard FileManager.default.fileExists(atPath: launcher.path) else {
            throw SommelierError.io("The installer finished but Steam.exe was not found. The log may show why; try `store install steam` again.")
        }

        if kind == .steam {
            try firstRunSteam(bottle: bottle, runtime: runtime, steamRoot: steamRoot, progress: progress, log: emit)
            try prepareSteam(bottle: bottle, runtime: runtime, log: emit)
        }

        bottle.game.executablePath = launcher.path
        bottle.game.arguments = kind == .steam ? ["-no-cef-sandbox"] : []
        bottle.store = kind
        bottle.notes = definition.notes
        try bottles.save(bottle)

        emit("\(definition.kind.displayName) installed in bottle \(bottle.id).")
        progress?(StoreInstallProgress(phase: .finished, message: "\(definition.kind.displayName) is ready"))
        return bottle
    }

    /// A complete Steam install has committed its manifest and UI. `steamapps`
    /// is intentionally not required: it only appears after signing in.
    public static func isCompleteSteamInstall(at steamRoot: URL) -> Bool {
        FileManager.default.fileExists(atPath: steamRoot.appendingPathComponent("clientui").path)
            && FileManager.default.fileExists(atPath: steamRoot.appendingPathComponent("package/steam_client_win32.installed").path)
    }

    /// An interrupted first run leaves a bootstrap-only Steam directory. Move it
    /// aside so the next install starts clean instead of hitting the same modal
    /// updater error.
    private func recoverIncompleteSteam(
        bottle: Bottle,
        runtime: WineRuntime,
        log: ((String) -> Void)?
    ) {
        let steamRoot = bottle.prefixURL.appendingPathComponent("drive_c/Program Files (x86)/Steam")
        guard FileManager.default.fileExists(atPath: steamRoot.path) else { return }
        guard !Self.isCompleteSteamInstall(at: steamRoot) else { return }

        runner.shutdown(bottle: bottle, runtime: runtime)
        Thread.sleep(forTimeInterval: 1)
        let stamp = Int(Date().timeIntervalSince1970)
        let backup = steamRoot.deletingLastPathComponent()
            .appendingPathComponent("Steam.incomplete-\(stamp)")
        do {
            try FileManager.default.moveItem(at: steamRoot, to: backup)
            log?("Moved an incomplete Steam install to \(backup.lastPathComponent).")
        } catch {
            log?("Could not move the incomplete Steam install: \(error.localizedDescription)")
        }
    }

    private func downloadInstaller(
        _ definition: StoreDefinition,
        from url: URL,
        progress: ((StoreInstallProgress) -> Void)?,
        log: ((String) -> Void)?
    ) throws -> URL {
        try AppPaths.ensureDirectories()
        let directory = AppPaths.cache.appendingPathComponent("stores/\(definition.kind.rawValue)", isDirectory: true)
        let installer = directory.appendingPathComponent(definition.installerName)

        let existingSize = fileSize(installer)
        if existingSize > 1_000_000 {
            log?("Using cached \(definition.installerName) (\(existingSize / 1_000_000) MB)")
            return installer
        }

        progress?(StoreInstallProgress(
            phase: .downloading,
            message: "Downloading \(definition.installerName) (\(definition.installerSizeMB) MB)",
            fraction: 0
        ))
        try Downloader.download(from: url, to: installer) { update in
            progress?(StoreInstallProgress(
                phase: .downloading,
                message: "Downloading \(definition.installerName)",
                fraction: update.fraction
            ))
        }
        guard fileSize(installer) > 1_000_000 else {
            throw SommelierError.downloadFailed("\(definition.installerName) is unexpectedly small")
        }
        return installer
    }

    private func runInstaller(
        _ definition: StoreDefinition,
        installer: URL,
        bottle: Bottle,
        runtime: WineRuntime,
        log: ((String) -> Void)?
    ) throws {
        let binary = try runtime.wineBinary()
        let environment = runner.environment(
            for: bottle,
            runtime: runtime,
            renderer: .wined3d,
            extraEnvironment: [:],
            debug: false
        )
        let arguments: [String]
        if definition.isMSI {
            arguments = ["msiexec", "/i", installer.path] + definition.silentArguments
        } else {
            arguments = [installer.path] + definition.silentArguments
        }

        log?("Running \(definition.installerName) silently…")
        let result = try ProcessRunner.run(
            binary,
            arguments: arguments,
            environment: environment,
            currentDirectory: installer.deletingLastPathComponent(),
            timeout: 1800,
            outputHandler: log
        )
        // NSIS installers often return non-zero even on success; the launcher
        // check in `install` is authoritative.
        if !result.succeeded {
            log?("Installer exited with \(result.exitCode); checking the result anyway.")
        }
    }

    /// SteamSetup only installs a bootstrap. The first launch downloads the real
    /// client (~2 GB). We let that finish, then shut Steam down and patch it.
    private func firstRunSteam(
        bottle: Bottle,
        runtime: WineRuntime,
        steamRoot: URL,
        progress: ((StoreInstallProgress) -> Void)?,
        log: ((String) -> Void)?
    ) throws {
        let clientUI = steamRoot.appendingPathComponent("clientui")
        let helper = steamRoot.appendingPathComponent("bin/cef/cef.win64/steamwebhelper.exe")
        let helperAlt = steamRoot.appendingPathComponent("bin/cef/cef.win7x64/steamwebhelper.exe")
        // The manifest is committed at the very end of the update. The client
        // window can appear before that, so it is NOT a safe readiness signal.
        let manifest = steamRoot.appendingPathComponent("package/steam_client_win32.installed")

        func clientReady() -> Bool {
            FileManager.default.fileExists(atPath: manifest.path)
                && FileManager.default.fileExists(atPath: clientUI.path)
                && (FileManager.default.fileExists(atPath: helper.path) || FileManager.default.fileExists(atPath: helperAlt.path))
        }

        if clientReady() {
            log?("Steam client files are already present.")
            return
        }

        // A previous interrupted attempt may have left the update lock behind.
        try? FileManager.default.removeItem(at: steamRoot.appendingPathComponent("steam.cfg"))

        progress?(StoreInstallProgress(
            phase: .firstRun,
            message: "Steam is downloading its client (~2 GB). This is the slow part; leave it running."
        ))

        let binary = try runtime.wineBinary()
        let environment = runner.environment(
            for: bottle,
            runtime: runtime,
            renderer: .wined3d,
            extraEnvironment: [:],
            debug: false
        )
        let launcher = steamRoot.appendingPathComponent("Steam.exe")
        let bootstrapLog = steamRoot.appendingPathComponent("logs/bootstrap_log.txt")
        let process = try ProcessRunner.start(
            binary,
            arguments: [launcher.path, "-no-cef-sandbox"],
            environment: environment,
            currentDirectory: steamRoot
        ) { log?($0) }

        let deadline = Date().addingTimeInterval(15 * 60)
        var ready = false
        var stalled = false
        var lastLogSize = fileSize(bootstrapLog)
        var lastProgress = Date()

        while Date() < deadline {
            if clientReady() {
                ready = true
                break
            }
            if !process.isRunning { break }

            let size = fileSize(bootstrapLog)
            if size != lastLogSize {
                lastLogSize = size
                lastProgress = Date()
            } else if Date().timeIntervalSince(lastProgress) > 240 {
                // A modal Steam error blocks the updater with no further log
                // output. Do not make the user wait the full 15 minutes.
                stalled = true
                log?("Steam's updater has not produced output for 4 minutes; stopping it.")
                break
            }
            Thread.sleep(forTimeInterval: 3)
        }

        // Give the updater a moment to commit its files, then close gracefully.
        if ready { Thread.sleep(forTimeInterval: 10) }
        _ = try? ProcessRunner.run(
            binary,
            arguments: [launcher.path, "-shutdown"],
            environment: environment,
            timeout: 60
        )
        Thread.sleep(forTimeInterval: 5)
        if process.isRunning { process.terminate() }

        guard ready else {
            let reason = stalled
                ? "Steam's updater stopped making progress."
                : "Steam's first-run download did not finish."
            throw SommelierError.io("\(reason) Do not open Steam.exe in Finder — it is a Windows app. Run Install Steam again from Sommelier. Log: \(bootstrapLog.path)")
        }
        log?("Steam client installed.")
    }

    // MARK: - Patch / launch

    /// Re-applies the CEF shim and update inhibition before every Steam launch.
    /// Steam restores its own helper when it updates, so this must be cheap and
    /// idempotent; it is.
    public func prepareSteam(
        bottle: Bottle,
        runtime: WineRuntime,
        log: ((String) -> Void)? = nil
    ) throws {
        let steamRoot = bottle.prefixURL.appendingPathComponent("drive_c/Program Files (x86)/Steam")
        guard FileManager.default.fileExists(atPath: steamRoot.path) else {
            throw SommelierError.io("Steam is not installed in this bottle.")
        }

        let wrapper = try wrapperBinary()
        let wrapperData = try Data(contentsOf: wrapper)
        let cefRoot = steamRoot.appendingPathComponent("bin/cef")
        let directories = (try? FileManager.default.contentsOfDirectory(
            at: cefRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var patched = 0
        for directory in directories {
            let name = directory.lastPathComponent
            guard name.hasPrefix("cef."), name.contains("x64") || name.contains("win64") else {
                continue
            }
            let target = directory.appendingPathComponent("steamwebhelper.exe")
            guard FileManager.default.fileExists(atPath: target.path) else { continue }

            let real = directory.appendingPathComponent("steamwebhelper_real.exe")
            let targetSize = fileSize(target)
            if targetSize >= Self.wrapperSizeCeiling {
                // Valve's binary: keep a copy before replacing it.
                if fileSize(real) < Self.wrapperSizeCeiling {
                    try? FileManager.default.removeItem(at: real)
                    try? FileManager.default.copyItem(at: target, to: real)
                }
            } else if !FileManager.default.fileExists(atPath: real.path) {
                throw SommelierError.io("\(directory.lastPathComponent) has a shim but Valve's original helper is gone. Reinstall Steam.")
            }

            try wrapperData.write(to: target, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            patched += 1
        }

        guard patched > 0 else {
            throw SommelierError.io("No 64-bit steamwebhelper.exe was found; Steam is incomplete. Reinstall it.")
        }

        let manifestPatched = patchManifest(steamRoot: steamRoot, wrapperSize: wrapperData.count, log: log)
        let cfg = steamRoot.appendingPathComponent("steam.cfg")
        let desired = "BootStrapperInhibitAll=enable\nBootStrapperForceSelfUpdate=disable\n"
        if manifestPatched {
            // Without this, the bootstrapper re-extracts steamwebhelper.exe on
            // every launch and silently throws away the shim.
            let current = (try? String(contentsOf: cfg, encoding: .utf8)) ?? ""
            if current != desired {
                try desired.write(to: cfg, atomically: true, encoding: .utf8)
                log?("Wrote steam.cfg (pins the client so the CEF shim survives).")
            }
        } else {
            // Let Steam repair itself rather than locking it out of an update.
            try? FileManager.default.removeItem(at: cfg)
            log?("warning: could not patch Steam's manifest; updates are left enabled so Steam can repair itself.")
        }
        log?("Steam CEF shim ready (\(patched) director\(patched == 1 ? "y" : "ies")).")
    }

    /// Steam verifies installed file sizes on launch. The shim is ~67 KB versus
    /// Valve's ~7 MB helper, so without updating the manifest Steam tries to
    /// "repair" the shim and (with updates inhibited) refuses to start at all.
    @discardableResult
    private func patchManifest(steamRoot: URL, wrapperSize: Int, log: ((String) -> Void)?) -> Bool {
        let manifest = steamRoot.appendingPathComponent("package/steam_client_win32.installed")
        guard let text = try? String(contentsOf: manifest, encoding: .utf8) else {
            log?("warning: Steam's file manifest was not found; the UI shim may be repaired on launch.")
            return false
        }

        var changed = 0
        var lines = text.components(separatedBy: "\n")
        for index in lines.indices where lines[index].contains("steamwebhelper.exe") {
            // Leave the 32-bit `cef.win7` helper alone: the shim is x86-64.
            if lines[index].contains("cef.win7\\") { continue }
            let parts = lines[index].split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            var fields = parts[1].split(separator: ";", omittingEmptySubsequences: false)
            guard !fields.isEmpty else { continue }
            fields[0] = Substring(String(wrapperSize))
            lines[index] = parts[0] + "," + fields.joined(separator: ";")
            changed += 1
        }

        guard changed > 0 else {
            log?("warning: no 64-bit steamwebhelper entry in Steam's manifest.")
            return false
        }
        do {
            try lines.joined(separator: "\n").write(to: manifest, atomically: true, encoding: .utf8)
            log?("Patched Steam's file manifest for \(changed) CEF helper entr\(changed == 1 ? "y" : "ies").")
            return true
        } catch {
            log?("warning: could not patch Steam's manifest: \(error.localizedDescription)")
            return false
        }
    }

    /// Starts the store UI (or focuses the running one).
    public func launchUI(
        bottle: Bottle,
        runtime: WineRuntime,
        onOutput: ((String) -> Void)? = nil
    ) throws -> WineRunner.RunningGame {
        if bottle.store == .steam {
            try prepareSteam(bottle: bottle, runtime: runtime, log: onOutput)
        }
        let executable = URL(fileURLWithPath: bottle.game.executablePath)
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw SommelierError.invalidExecutable(executable.path)
        }

        var arguments = bottle.game.arguments
        if bottle.store == .steam, !arguments.contains(Self.steamOpenURL) {
            arguments.append(Self.steamOpenURL)
        }
        return try runner.run(
            bottle: bottle,
            executable: executable,
            arguments: arguments,
            onOutput: onOutput
        )
    }

    /// Opens a Steam store/install page. Starts Steam if it is not running, or
    /// forwards the URL to the running client.
    public func openSteamPage(
        appID: String,
        bottle: Bottle,
        runtime: WineRuntime,
        onOutput: ((String) -> Void)? = nil
    ) throws -> WineRunner.RunningGame {
        guard bottle.store == .steam else {
            throw SommelierError.io("This is not a Steam bottle.")
        }
        try prepareSteam(bottle: bottle, runtime: runtime, log: onOutput)
        let executable = URL(fileURLWithPath: bottle.game.executablePath)
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw SommelierError.invalidExecutable(executable.path)
        }
        var arguments = bottle.game.arguments
        if !arguments.contains("-no-cef-sandbox") {
            arguments.append("-no-cef-sandbox")
        }
        arguments.append("steam://store/\(appID)")
        return try runner.run(
            bottle: bottle,
            executable: executable,
            arguments: arguments,
            onOutput: onOutput
        )
    }

    /// Quits the store client and starts it again. This is the reliable escape
    /// hatch when Steam is running without a visible window.
    public func restartUI(
        bottle: Bottle,
        runtime: WineRuntime,
        onOutput: ((String) -> Void)? = nil
    ) throws -> WineRunner.RunningGame {
        runner.shutdown(bottle: bottle, runtime: runtime)
        Thread.sleep(forTimeInterval: 2)
        return try launchUI(bottle: bottle, runtime: runtime, onOutput: onOutput)
    }

    /// Launches a game through its store, so DRM, updates and Steam API work.
    public func play(
        _ game: StoreGame,
        in bottle: Bottle,
        runtime: WineRuntime,
        onOutput: ((String) -> Void)? = nil
    ) throws -> WineRunner.RunningGame {
        if bottle.store == .steam {
            try prepareSteam(bottle: bottle, runtime: runtime, log: onOutput)
        }
        let launcher = URL(fileURLWithPath: bottle.game.executablePath)
        guard FileManager.default.fileExists(atPath: launcher.path) else {
            throw SommelierError.invalidExecutable(launcher.path)
        }
        return try runner.run(
            bottle: bottle,
            executable: launcher,
            arguments: ["-applaunch", game.appID],
            onOutput: onOutput
        )
    }

    // MARK: - Installed games

    public func installedGames(in bottle: Bottle) -> [StoreGame] {
        guard bottle.store == .steam else { return [] }
        let steamapps = bottle.prefixURL.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps")
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: steamapps,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var games: [StoreGame] = []
        for manifest in contents where manifest.lastPathComponent.hasPrefix("appmanifest_") && manifest.pathExtension == "acf" {
            guard let text = try? String(contentsOf: manifest, encoding: .utf8) else { continue }
            let fields = VDF.pairs(in: text)
            guard let appID = fields["appid"], let name = fields["name"], let installDir = fields["installdir"] else {
                continue
            }
            if appID == "228980" { continue } // Steamworks Common Redistributables
            let directory = steamapps.appendingPathComponent("common/\(installDir)", isDirectory: true)
            let installed = FileManager.default.fileExists(atPath: directory.path)
            games.append(StoreGame(
                id: "steam:\(appID)",
                store: .steam,
                appID: appID,
                name: name,
                installDirectory: directory.path,
                isInstalled: installed
            ))
        }
        return games.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Helpers

    public func wrapperBinary() throws -> URL {
        if let override = ProcessInfo.processInfo.environment["SOMMELIER_STEAM_WRAPPER"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        guard let asset = AppPaths.asset("steam/steamwebhelper.exe") else {
            throw SommelierError.io("Bundled Steam CEF shim is missing (Resources/steam/steamwebhelper.exe).")
        }
        let digest = try Hashing.sha256(ofFileAt: asset)
        guard digest == Self.steamWrapperSHA256 else {
            throw SommelierError.io("Steam CEF shim checksum mismatch; the bundled asset is corrupted.")
        }
        return asset
    }

    func fileSize(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
    }
}
