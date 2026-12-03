import Foundation

/// Creates prefixes, applies recipes and launches games.
///
/// The runner is intentionally synchronous: callers (the CLI, or the app's
/// background queue) decide how to parallelise. All long-running steps emit a
/// log line so the UI can show what Wine is doing.
public final class WineRunner {
    public struct LaunchOptions {
        public var extraArguments: [String]
        public var debug: Bool

        public init(extraArguments: [String] = [], debug: Bool = false) {
            self.extraArguments = extraArguments
            self.debug = debug
        }
    }

    public struct RunningGame {
        public let bottle: Bottle
        public let log: GameLog
        public let process: RunningProcess
        public let command: [String]

        public var logURL: URL { log.url }
    }

    private let store: BottleStore
    private let runtimes: RuntimeManager
    private let recipes: RecipeStore
    private let winetricks: WinetricksManager

    public init(
        store: BottleStore = BottleStore(),
        runtimes: RuntimeManager = RuntimeManager(),
        recipes: RecipeStore = RecipeStore(),
        winetricks: WinetricksManager = WinetricksManager()
    ) {
        self.store = store
        self.runtimes = runtimes
        self.recipes = recipes
        self.winetricks = winetricks
    }

    public func isPrefixReady(_ bottle: Bottle) -> Bool {
        let system32 = bottle.prefixURL.appendingPathComponent("drive_c/windows/system32")
        return FileManager.default.fileExists(atPath: system32.path)
    }

    /// Boots a fresh prefix with `wineboot`. Safe to call on an existing prefix.
    public func ensurePrefix(
        bottle: Bottle,
        runtime: WineRuntime,
        log: ((String) -> Void)? = nil
    ) throws {
        try AppPaths.ensureDirectories()
        guard !isPrefixReady(bottle) else { return }

        try FileManager.default.createDirectory(at: bottle.prefixURL, withIntermediateDirectories: true)
        let binary = try runtime.wineBinary()
        var env = environment(for: bottle, runtime: runtime, renderer: .wined3d, extraEnvironment: [:], debug: false)
        env["WINEARCH"] = "win64"
        env["WINEDEBUG"] = "-all"

        log?("Creating Windows prefix at \(bottle.prefixURL.path)…")
        let result = try ProcessRunner.run(
            binary,
            arguments: ["wineboot", "-u"],
            environment: env,
            timeout: 600,
            outputHandler: log
        )

        guard isPrefixReady(bottle) else {
            throw SommelierError.prefixCreationFailed(
                result.succeeded
                    ? "wineboot finished but no drive_c was created."
                    : "wineboot exited with code \(result.exitCode). \(result.output.suffix(1200))"
            )
        }
        log?("Prefix ready.")
    }

    /// Runs every recipe step that has not run in this bottle yet.
    ///
    /// Steps are recorded in `bottle.appliedSteps` and saved after each success,
    /// so a failed dependency download does not force a full replay.
    @discardableResult
    public func apply(
        recipe: Recipe,
        to bottle: Bottle,
        runtime: WineRuntime,
        log: ((String) -> Void)? = nil
    ) throws -> Bottle {
        for requirement in recipe.requirements ?? [] {
            if ProcessRunner.which(requirement) == nil {
                throw SommelierError.recipeInvalid(
                    id: recipe.id,
                    reason: "requires '\(requirement)'. Install it first, for example: brew install \(requirement)"
                )
            }
        }

        var updated = bottle
        let binary = try runtime.wineBinary()

        for step in recipe.steps where !updated.appliedSteps.contains(step.stepID) {
            log?("Recipe step: \(step.summary)")
            switch step.type {
            case .winetricks:
                let result = try winetricks.run(
                    verbs: step.verbs ?? [],
                    bottle: updated,
                    runtime: runtime,
                    log: log
                )
                guard result.succeeded else {
                    throw SommelierError.commandFailed(
                        executable: "winetricks \(step.verbs ?? [])",
                        exitCode: result.exitCode,
                        output: result.output
                    )
                }

            case .dllOverride:
                if let name = step.name, let value = step.value {
                    updated.dllOverrides[name] = value
                }

            case .env:
                if let name = step.name, let value = step.value {
                    updated.environment[name] = value
                }

            case .registry:
                guard let key = step.key, let name = step.name, let value = step.value else { break }
                let env = environment(for: updated, runtime: runtime, renderer: updated.renderer, extraEnvironment: [:], debug: false)
                let result = try ProcessRunner.run(
                    binary,
                    arguments: ["reg", "add", key, "/v", name, "/d", value, "/f"],
                    environment: env,
                    timeout: 120
                )
                guard result.succeeded else {
                    throw SommelierError.commandFailed(
                        executable: "wine reg add \(name)",
                        exitCode: result.exitCode,
                        output: result.output
                    )
                }
            }

            updated.appliedSteps.append(step.stepID)
            try store.save(updated)
        }
        return updated
    }

    /// Installs DXVK into a bottle and switches it to the DXVK renderer.
    @discardableResult
    public func installDXVK(
        bottle: Bottle,
        runtime: WineRuntime,
        progress: ((Double, String) -> Void)? = nil,
        log: ((String) -> Void)? = nil
    ) throws -> Bottle {
        try ensurePrefix(bottle: bottle, runtime: runtime, log: log)
        let installer = ComponentInstaller()
        try installer.install(ComponentCatalog.dxvkMacOS, into: bottle, progress: progress, log: log)

        var updated = try store.load(id: bottle.id)
        updated.renderer = .dxvk
        let step = "component:\(ComponentCatalog.dxvkMacOS.id)"
        if !updated.appliedSteps.contains(step) {
            updated.appliedSteps.append(step)
        }
        try store.save(updated)
        log?("DXVK installed. Renderer set to DXVK.")
        return updated
    }

    /// Full environment for a Wine invocation.
    ///
    /// Order matters: Wine's own variables (WINEPREFIX, WINEDLLOVERRIDES, …) are
    /// applied last so a recipe cannot accidentally point a game at another prefix.
    public func environment(
        for bottle: Bottle,
        runtime: WineRuntime,
        renderer: Renderer? = nil,
        extraEnvironment: [String: String],
        debug: Bool
    ) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (key, value) in bottle.environment { env[key] = value }
        for (key, value) in extraEnvironment { env[key] = value }

        let binary = (try? runtime.wineBinary()) ?? runtime.installURL
        env["WINEPREFIX"] = bottle.prefixURL.path
        env["WINEDEBUG"] = debug ? "warn+all" : "-all"
        // MoltenVK is chatty at startup; its info log is useful only while debugging.
        if env["MVK_CONFIG_LOG_LEVEL"] == nil {
            env["MVK_CONFIG_LOG_LEVEL"] = debug ? "3" : "0"
        }
        env["PATH"] = ([binary.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]).joined(separator: ":")

        let effective = renderer ?? bottle.renderer
        var overrides = bottle.dllOverrides
        switch effective {
        case .dxvk:
            overrides["d3d10core"] = "native,builtin"
            overrides["d3d11"] = "native,builtin"
            env["DXVK_ASYNC"] = env["DXVK_ASYNC"] ?? "1"
        case .wined3d:
            overrides["d3d10core"] = "builtin"
            overrides["d3d11"] = "builtin"
        case .dxmt:
            // Highball's patched Wine reads WINEDLLPATH_PREPEND and loads the
            // DXMT overlay (D3D11 -> Metal) from the graphics engine.
            if let root = runtime.graphicsEngineRoot {
                let frameworks = root.appendingPathComponent("frameworks").path
                env["WINEDLLPATH_PREPEND"] = root.appendingPathComponent("renderers/dxmt/wine").path
                env["DYLD_FALLBACK_LIBRARY_PATH"] = "\(frameworks):\(frameworks)/GStreamer.framework/Versions/1.0/lib"
                env["DYLD_FALLBACK_FRAMEWORK_PATH"] = frameworks
                env["GST_PLUGIN_PATH"] = "\(frameworks)/GStreamer.framework/Versions/1.0/lib/gstreamer-1.0"
                env["WINEDEBUG"] = debug ? "warn+all" : "fixme-all"
                env["MVK_CONFIG_LOG_LEVEL"] = "0"
            } else {
                overrides["d3d10core"] = "builtin"
                overrides["d3d11"] = "builtin"
            }
        case .d3dmetal:
            // D3DMetal ships inside GPTK and installs its own overrides.
            break
        case .auto:
            if ComponentInstaller().isInstalled(ComponentCatalog.dxvkMacOS, in: bottle) {
                overrides["d3d10core"] = "native,builtin"
                overrides["d3d11"] = "native,builtin"
                env["DXVK_ASYNC"] = env["DXVK_ASYNC"] ?? "1"
            }
        }
        if !overrides.isEmpty {
            env["WINEDLLOVERRIDES"] = overrides
                .map { "\($0.key)=\($0.value)" }
                .sorted()
                .joined(separator: ";")
        }
        return env
    }

    /// Creates the prefix (if needed), applies the recipe, then starts the game.
    public func launch(
        bottle: Bottle,
        recipe: Recipe?,
        options: LaunchOptions = LaunchOptions(),
        onOutput: ((String) -> Void)? = nil
    ) throws -> RunningGame {
        let runtime = try runtimes.requireRuntime(bottle.runtimeID)
        let binary = try runtime.wineBinary()

        guard FileManager.default.fileExists(atPath: bottle.game.executablePath) else {
            throw SommelierError.invalidExecutable(bottle.game.executablePath)
        }

        let arguments = (recipe?.launchArguments ?? []) + bottle.game.arguments + options.extraArguments
        let command = [binary.path, bottle.game.executablePath] + arguments

        // The log exists before anything slow happens, so a failed wineboot is diagnosable.
        let log = try GameLog(bottleID: bottle.id, header: [
            "=== Sommelier launch \(Self.timestamp()) ===",
            "Bottle:   \(bottle.name) [\(bottle.id)]",
            "Runtime:  \(runtime.displayName) (\(runtime.version), \(runtime.arch.rawValue))",
            "Renderer: \(bottle.renderer.rawValue)",
            "Executable: \(bottle.game.executablePath)",
            "Command:  \(command.joined(separator: " "))",
            "WINEPREFIX: \(bottle.prefixURL.path)",
            "--- output ---",
        ])

        func emit(_ line: String) {
            let text = line.hasSuffix("\n") ? line : line + "\n"
            log.append(text)
            onOutput?(text)
        }

        var updated = bottle
        try ensurePrefix(bottle: updated, runtime: runtime, log: emit)

        if let recipe {
            updated = try apply(recipe: recipe, to: updated, runtime: runtime, log: emit)
        }

        let environment = environment(
            for: updated,
            runtime: runtime,
            extraEnvironment: recipe?.environment ?? [:],
            debug: options.debug
        )
        if let overrides = environment["WINEDLLOVERRIDES"] {
            log.append("WINEDLLOVERRIDES: \(overrides)\n")
        }

        updated.lastPlayedAt = Date()
        try store.save(updated)

        let process = try ProcessRunner.start(
            binary,
            arguments: [updated.game.executablePath] + arguments,
            environment: environment,
            currentDirectory: updated.game.resolvedWorkingDirectory
        ) { text in
            log.append(text)
            onOutput?(text)
        }

        process.onExit { [weak log] _ in
            log?.append("\n--- game exited ---\n")
            log?.close()
        }

        return RunningGame(bottle: updated, log: log, process: process, command: command)
    }

    /// Runs an arbitrary Windows executable in an existing bottle.
    ///
    /// Used by store integration: Steam itself, or `Steam.exe -applaunch <id>`.
    /// The caller is responsible for the prefix and any store patches.
    public func run(
        bottle: Bottle,
        executable: URL,
        arguments: [String],
        options: LaunchOptions = LaunchOptions(),
        onOutput: ((String) -> Void)? = nil
    ) throws -> RunningGame {
        let runtime = try runtimes.requireRuntime(bottle.runtimeID)
        let binary = try runtime.wineBinary()
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw SommelierError.invalidExecutable(executable.path)
        }

        let environment = environment(
            for: bottle,
            runtime: runtime,
            extraEnvironment: [:],
            debug: options.debug
        )
        let command = [binary.path, executable.path] + arguments
        let log = try GameLog(bottleID: bottle.id, header: [
            "=== Sommelier launch \(Self.timestamp()) ===",
            "Bottle:   \(bottle.name) [\(bottle.id)]\(bottle.store.map { " · \($0.displayName)" } ?? "")",
            "Runtime:  \(runtime.displayName) (\(runtime.version), \(runtime.arch.rawValue))",
            "Executable: \(executable.path)",
            "Command:  \(command.joined(separator: " "))",
            "WINEPREFIX: \(bottle.prefixURL.path)",
            "--- output ---",
        ])

        do {
            let process = try ProcessRunner.start(
                binary,
                arguments: [executable.path] + arguments,
                environment: environment,
                currentDirectory: executable.deletingLastPathComponent()
            ) { text in
                log.append(text)
                onOutput?(text)
            }
            process.onExit { [weak log] _ in
                log?.append("\n--- exited ---\n")
                log?.close()
            }
            return RunningGame(bottle: bottle, log: log, process: process, command: command)
        } catch {
            log.close()
            throw error
        }
    }

    /// Stops every Windows process in this bottle (wineserver -k).
    public func shutdown(bottle: Bottle, runtime: WineRuntime, timeout: TimeInterval = 30) {
        let binary = (try? runtime.wineBinary()) ?? runtime.installURL
        let wineserver = binary.deletingLastPathComponent().appendingPathComponent("wineserver")
        guard FileManager.default.isExecutableFile(atPath: wineserver.path) else { return }
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = bottle.prefixURL.path
        env["WINEDEBUG"] = "-all"
        _ = try? ProcessRunner.run(wineserver, arguments: ["-k"], environment: env, timeout: timeout)
    }

    public func recipe(for bottle: Bottle) -> Recipe? {
        guard let recipeID = bottle.recipeID else { return nil }
        return recipes.recipe(id: recipeID)
    }

    /// Human hints for common failure signatures in a launch log.
    public static func diagnose(log: String) -> [String] {
        let lowered = log.lowercased()
        var hints: [String] = []
        if lowered.contains("unhandled exception") || lowered.contains("0xc000007b") {
            hints.append("The game crashed at startup. Most indie titles need the Visual C++ runtime: run `sommelier winetricks <bottle> vcrun2022`.")
        }
        if lowered.contains("err:module") && lowered.contains("import_dll") {
            hints.append("A DLL is missing. Install the game's redistributables: `sommelier winetricks <bottle> vcrun2022`.")
        }
        if lowered.contains("dxvk") && (lowered.contains("failed") || lowered.contains("error")) {
            hints.append("DXVK could not initialise. Switch the bottle's renderer to WineD3D, or update the runtime.")
        }
        if lowered.contains("vulkan") && lowered.contains("error") {
            hints.append("Vulkan/MoltenVK failed. WineD3D (OpenGL) is the safer fallback for this game.")
        }
        if lowered.contains("failed to initialize graphics") || lowered.contains("d3d11") && lowered.contains("not found") {
            hints.append("Direct3D initialisation failed. Try the D3DMetal renderer with a Game Porting Toolkit runtime, or WineD3D.")
        }
        return Array(hints.prefix(3))
    }

    static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }
}
