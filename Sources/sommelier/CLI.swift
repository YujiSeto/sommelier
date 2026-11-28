import Foundation
import SommelierKit

/// Command-line interface: the same engine the app uses, scriptable and testable.
struct CLI {
    let store = BottleStore()
    let runtimes = RuntimeManager()
    let recipes = RecipeStore()
    let scanner = GameScanner()
    let runner = WineRunner()
    let storeManager = StoreManager()

    static var version: String { SommelierVersion.current }

    func main(_ tokens: [String]) -> Int32 {
        let args = Arguments(tokens)
        if args.has("version") {
            print("sommelier \(Self.version)")
            return 0
        }
        if args.has("help") {
            printHelp()
            return 0
        }
        guard let command = args.positional.first else {
            printHelp()
            return 0
        }

        do {
            switch command {
            case "help", "--help", "-h":
                printHelp()
                return 0
            case "version", "--version":
                print("sommelier \(Self.version)")
                return 0
            case "doctor":
                return try doctorCommand(args)
            case "runtimes", "runtime":
                return try runtimesCommand(Array(args.positional.dropFirst()), args)
            case "recipes", "recipe":
                return try recipesCommand(Array(args.positional.dropFirst()), args)
            case "scan":
                return try scanCommand(args)
            case "bottles", "bottle":
                return try bottlesCommand(Array(args.positional.dropFirst()), args)
            case "run":
                return try runCommand(args)
            case "play":
                return try playCommand(args)
            case "logs", "log":
                return try logsCommand(args)
            case "dxvk":
                return try dxvkCommand(Array(args.positional.dropFirst()), args)
            case "winetricks":
                return try winetricksCommand(args)
            case "store", "stores":
                return try storeCommand(Array(args.positional.dropFirst()), args)
            case "graphics", "engine":
                return try graphicsCommand(Array(args.positional.dropFirst()), args)
            case "steam":
                return try steamCommand(Array(args.positional.dropFirst()), args)
            case "update":
                return try updateCommand(Array(args.positional.dropFirst()), args)
            case "selftest":
                return try selfTestCommand(args)
            default:
                Terminal.error("unknown command '\(command)'. See `sommelier help`.")
                return 2
            }
        } catch {
            Terminal.error(errorText(error))
            return 1
        }
    }

    private func errorText(_ error: Error) -> String {
        (error as? SommelierError)?.description ?? error.localizedDescription
    }

    // MARK: - doctor

    private func doctorCommand(_ args: Arguments) throws -> Int32 {
        let report = Doctor(runtimes: runtimes, bottles: store).run()
        if args.has("json") {
            printJSON(report)
            return report.isHealthy ? 0 : 1
        }

        print(Terminal.bold("Sommelier doctor"))
        print(Terminal.dim("macOS \(HostInfo.macOSVersion) · \(HostInfo.chipName) · \(HostInfo.memoryGB) GB"))
        print("")
        for check in report.checks {
            let symbol: String
            switch check.status {
            case .ok: symbol = Terminal.green("✓")
            case .warning: symbol = Terminal.yellow("!")
            case .failure: symbol = Terminal.red("✗")
            case .info: symbol = Terminal.cyan("·")
            }
            print("  \(symbol) \(check.name.padding(toLength: 26, withPad: " ", startingAt: 0))\(check.detail)")
            if let suggestion = check.suggestion {
                print("    \(Terminal.dim("→ " + suggestion))")
            }
        }
        print("")
        if report.isHealthy {
            print(Terminal.green("Ready to play.") + " Install or create a bottle with `sommelier play --exe <game.exe>`.")
        } else {
            print(Terminal.yellow("Some checks need attention before games will run."))
        }
        return report.isHealthy ? 0 : 1
    }

    // MARK: - runtimes

    private func runtimesCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "list"
        switch action {
        case "list":
            let installed = runtimes.installed()
            if args.has("json") {
                printJSON(installed)
                return 0
            }
            if installed.isEmpty {
                print("No runtimes installed.")
                print(Terminal.dim("Install one with: sommelier runtimes install latest"))
                return 0
            }
            print(Terminal.bold("Installed runtimes"))
            for runtime in installed {
                print("  \(Terminal.cyan(runtime.id))")
                print("    \(runtime.displayName) · \(runtime.version) · \(runtime.arch.rawValue) · \(runtime.kind.displayName)")
                print(Terminal.dim("    \(runtime.installPath)"))
            }
            return 0

        case "available":
            let all = RuntimeCatalog.all
            if args.has("json") {
                printJSON(all.map { AvailableRuntimeJSON(catalog: $0) })
                return 0
            }
            print(Terminal.bold("Available runtimes"))
            for runtime in all {
                print("  \(Terminal.cyan(runtime.id))  \(runtime.displayName)  \(runtime.sizeMB) MB")
                print(Terminal.dim("    \(runtime.summary)"))
            }
            print(Terminal.dim("  latest  Newest Wine development build from Gcenx (resolved on install)"))
            return 0

        case "install":
            let target = subcommands.dropFirst().first ?? "latest"
            let catalog: CatalogRuntime
            if target == "latest" {
                print("Looking up the latest Wine build…")
                catalog = try RuntimeCatalog.fetchLatestWine()
                print("  \(catalog.displayName) · \(catalog.sizeMB) MB")
            } else if let found = RuntimeCatalog.find(target) {
                catalog = found
            } else {
                throw SommelierError.runtimeNotFound(target)
            }

            let runtime = try runtimes.install(catalog, progress: { progress in
                if let download = progress.download, let fraction = download.fraction {
                    Terminal.progress("\(Int(download.megabytesReceived))/\(Int(download.megabytesTotal)) MB", fraction: fraction)
                } else {
                    Terminal.progress(progress.message, fraction: nil)
                }
            }, log: { line in
                print(Terminal.dim("  " + line))
            })
            Terminal.clearProgress()
            print(Terminal.green("✓ Installed \(runtime.displayName)"))
            print("  \(runtime.installPath)")
            if args.has("json") { printJSON(runtime) }
            return 0

        case "add":
            let positional = Array(subcommands.dropFirst())
            guard positional.count >= 2 else {
                throw SommelierError.io("usage: sommelier runtimes add <name> <path> [--kind wine|gptk|crossover] [--arch arm64]")
            }
            let name = positional[0]
            let path = URL(fileURLWithPath: (positional[1] as NSString).expandingTildeInPath, isDirectory: true)
            let kind = RuntimeKind(rawValue: args.value("kind") ?? "custom") ?? .custom
            let arch = args.value("arch").flatMap(RuntimeArch.init(rawValue:))
            let runtime = try runtimes.addLocal(name: name, path: path, kind: kind, arch: arch)
            print(Terminal.green("✓ Registered \(runtime.displayName)"))
            print("  id: \(runtime.id)")
            return 0

        case "remove":
            guard let id = subcommands.dropFirst().first else {
                throw SommelierError.io("usage: sommelier runtimes remove <id>")
            }
            try runtimes.remove(id: id)
            print(Terminal.green("✓ Removed \(id)"))
            return 0

        default:
            throw SommelierError.io("unknown runtimes subcommand '\(action)'. Try list, available, install, add, remove.")
        }
    }

    // MARK: - recipes

    private func recipesCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "list"
        switch action {
        case "list":
            let (all, issues) = recipes.load()
            for issue in issues {
                Terminal.warn("\(issue.url.lastPathComponent): \(issue.message)")
            }
            if args.has("json") {
                printJSON(all)
                return 0
            }
            if all.isEmpty {
                print("No recipes found. Bundled recipes live in Resources/recipes.")
                return 0
            }
            print(Terminal.bold("Recipes (\(all.count))"))
            for recipe in all {
                let badge: String
                switch recipe.status {
                case .verified, .playable: badge = Terminal.green("●")
                case .launchable: badge = Terminal.yellow("●")
                case .broken: badge = Terminal.red("●")
                case .unverified: badge = Terminal.dim("●")
                }
                print("  \(badge) \(recipe.id.padding(toLength: 28, withPad: " ", startingAt: 0)) \(recipe.status.displayName.padding(toLength: 11, withPad: " ", startingAt: 0)) \(recipe.title)")
            }
            return 0

        case "show":
            guard let id = subcommands.dropFirst().first else {
                throw SommelierError.io("usage: sommelier recipes show <id>")
            }
            guard let recipe = recipes.recipe(id: id) else {
                throw SommelierError.recipeNotFound(id)
            }
            printJSON(recipe)
            return 0

        case "validate":
            let paths = Array(subcommands.dropFirst())
            var files: [URL] = []
            if paths.isEmpty {
                for directory in AppPaths.recipeSearchPaths {
                    let contents = (try? FileManager.default.contentsOfDirectory(
                        at: directory,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    files.append(contentsOf: contents.filter { $0.pathExtension == "json" })
                }
            } else {
                files = paths.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            }

            var failures = 0
            for file in files {
                do {
                    let recipe = try recipes.validate(path: file)
                    print(Terminal.green("✓") + " \(recipe.id)  \(recipe.title)")
                } catch {
                    failures += 1
                    print(Terminal.red("✗") + " \(file.lastPathComponent): \(errorText(error))")
                }
            }
            print(failures == 0 ? Terminal.green("\(files.count) recipe(s) valid") : Terminal.red("\(failures) invalid recipe(s)"))
            return failures == 0 ? 0 : 1

        default:
            throw SommelierError.io("unknown recipes subcommand '\(action)'. Try list, show, validate.")
        }
    }

    // MARK: - scan

    private func scanCommand(_ args: Arguments) throws -> Int32 {
        let games = scanner.scanAll()
        if args.has("json") {
            printJSON(games)
            return 0
        }
        guard !games.isEmpty else {
            print("No games found in the Steam library or ~/Games.")
            return 0
        }
        print(Terminal.bold("Games found (\(games.count))"))
        for game in games {
            let suffix = game.hasNativeMacVersion ? Terminal.dim("  (native macOS build present)") : ""
            print("  \(Terminal.cyan(game.name))\(suffix)")
            print(Terminal.dim("    \(game.installDirectory)"))
            for exe in game.executables.prefix(3) {
                print("    → \(exe)")
            }
        }
        print("")
        print(Terminal.dim("Create a bottle with: sommelier play --exe <path-to-exe> --name \"<game>\""))
        return 0
    }

    // MARK: - bottles

    private func bottlesCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "list"
        switch action {
        case "list":
            let allBottles = store.list()
            let bottles = allBottles.filter { !$0.isStore }
            if args.has("json") {
                printJSON(allBottles)
                return 0
            }
            if bottles.isEmpty {
                print("No game bottles yet.")
                if allBottles.contains(where: { $0.isStore }) {
                    print(Terminal.dim("Store bottles are managed with `sommelier store list`."))
                } else {
                    print(Terminal.dim("Create one with: sommelier play --exe /path/to/game.exe"))
                }
                return 0
            }
            print(Terminal.bold("Game bottles (\(bottles.count))"))
            for bottle in bottles {
                print("  \(Terminal.cyan(bottle.name))  \(Terminal.dim("[\(bottle.id)]"))")
                print("    \(bottle.compat.displayName) · \(bottle.runtimeID) · \(bottle.renderer.displayName)")
                print(Terminal.dim("    \(bottle.game.executablePath)"))
            }
            return 0

        case "create":
            let exePath = (try args.requiredValue("exe") as NSString).expandingTildeInPath
            let executable = URL(fileURLWithPath: exePath)
            guard executable.pathExtension.lowercased() == "exe" else {
                throw SommelierError.invalidExecutable(exePath)
            }
            guard FileManager.default.fileExists(atPath: executable.path) else {
                throw SommelierError.invalidExecutable(exePath)
            }
            let name = args.value("name") ?? executable.deletingPathExtension().lastPathComponent
            let runtime = try resolveRuntime(args)
            let source = args.value("source").flatMap(GameSource.init(rawValue:)) ?? .manual

            var recipeID: String?
            if let requested = args.value("recipe") {
                guard recipes.recipe(id: requested) != nil else {
                    throw SommelierError.recipeNotFound(requested)
                }
                recipeID = requested
            } else if let auto = recipes.match(gameName: name, appID: args.value("appid")) {
                recipeID = auto.id
            }

            let renderer = args.value("renderer").flatMap(Renderer.init(rawValue:)) ?? .auto
            let game = GameTarget(
                executablePath: executable.path,
                source: source,
                appID: args.value("appid")
            )
            let bottle = try store.create(
                name: name,
                game: game,
                runtimeID: runtime.id,
                recipeID: recipeID,
                renderer: renderer
            )
            print(Terminal.green("✓ Created bottle \(bottle.name) [\(bottle.id)]"))
            if let recipeID { print("  recipe: \(recipeID)") }
            return 0

        case "show":
            guard let query = subcommands.dropFirst().first else {
                throw SommelierError.io("usage: sommelier bottles show <id|name>")
            }
            guard let bottle = store.find(query) else {
                throw SommelierError.bottleNotFound(query)
            }
            if args.has("json") {
                printJSON(bottle)
                return 0
            }
            print(Terminal.bold(bottle.name) + "  \(Terminal.dim("[\(bottle.id)]"))")
            print("  status:   \(bottle.compat.displayName)")
            print("  runtime:  \(bottle.runtimeID)")
            print("  renderer: \(bottle.renderer.displayName)")
            print("  exe:      \(bottle.game.executablePath)")
            print("  prefix:   \(bottle.prefixURL.path)\(runner.isPrefixReady(bottle) ? "" : Terminal.yellow("  (not created yet)"))")
            if let recipeID = bottle.recipeID { print("  recipe:   \(recipeID)") }
            if !bottle.appliedSteps.isEmpty {
                print("  applied:  \(bottle.appliedSteps.joined(separator: ", "))")
            }
            if let last = bottle.lastPlayedAt {
                print("  played:   \(Self.dateFormatter.string(from: last))")
            }
            if let log = LogStore.latest(bottleID: bottle.id) {
                print("  log:      \(log.path)")
            }
            if bottle.game.arguments.isEmpty == false {
                print("  args:     \(bottle.game.arguments.joined(separator: " "))")
            }
            if !bottle.notes.isEmpty { print("  notes:    \(bottle.notes)") }
            return 0

        case "delete":
            guard let query = subcommands.dropFirst().first else {
                throw SommelierError.io("usage: sommelier bottles delete <id|name> [--yes]")
            }
            guard let bottle = store.find(query) else {
                throw SommelierError.bottleNotFound(query)
            }
            if !args.has("yes") {
                print("Delete bottle '\(bottle.name)' and its Windows prefix? [y/N] ", terminator: "")
                guard let answer = readLine()?.lowercased(), answer == "y" || answer == "yes" else {
                    print("Cancelled.")
                    return 0
                }
            }
            if let runtime = runtimes.runtime(id: bottle.runtimeID) {
                runner.shutdown(bottle: bottle, runtime: runtime)
            }
            try store.delete(id: bottle.id)
            print(Terminal.green("✓ Deleted \(bottle.name)"))
            return 0

        default:
            throw SommelierError.io("unknown bottles subcommand '\(action)'. Try list, create, show, delete.")
        }
    }

    // MARK: - run / play

    private func runCommand(_ args: Arguments) throws -> Int32 {
        guard let query = args.positional.dropFirst().first else {
            throw SommelierError.io("usage: sommelier run <id|name> [--recipe id] [--debug] [-- <game args>]")
        }
        guard let bottle = store.find(query) else {
            throw SommelierError.bottleNotFound(query)
        }
        return try launch(bottle, args: args)
    }

    private func playCommand(_ args: Arguments) throws -> Int32 {
        let exePath: String
        if let provided = args.value("exe") {
            exePath = (provided as NSString).expandingTildeInPath
        } else if let query = args.positional.dropFirst().first, let bottle = store.find(query) {
            return try launch(bottle, args: args)
        } else {
            throw SommelierError.io("usage: sommelier play --exe /path/to/game.exe [--name \"Game\"]")
        }

        let executable = URL(fileURLWithPath: exePath)
        guard FileManager.default.fileExists(atPath: executable.path), executable.pathExtension.lowercased() == "exe" else {
            throw SommelierError.invalidExecutable(exePath)
        }
        let name = args.value("name") ?? executable.deletingPathExtension().lastPathComponent

        if let existing = store.list().first(where: { $0.game.executablePath == executable.path }) {
            return try launch(existing, args: args)
        }

        let runtime = try resolveRuntime(args)
        let recipe = args.value("recipe").flatMap { recipes.recipe(id: $0) }
            ?? recipes.match(gameName: name, appID: args.value("appid"))
        let renderer = args.value("renderer").flatMap(Renderer.init(rawValue:)) ?? .auto
        let bottle = try store.create(
            name: name,
            game: GameTarget(executablePath: executable.path, source: .manual, appID: args.value("appid")),
            runtimeID: runtime.id,
            recipeID: recipe?.id,
            renderer: renderer
        )
        print(Terminal.dim("Created bottle \(bottle.name) [\(bottle.id)]"))
        return try launch(bottle, args: args)
    }

    private func launch(_ bottle: Bottle, args: Arguments) throws -> Int32 {
        let recipe: Recipe?
        if let requested = args.value("recipe") {
            guard let found = recipes.recipe(id: requested) else {
                throw SommelierError.recipeNotFound(requested)
            }
            recipe = found
        } else if let recipeID = bottle.recipeID {
            recipe = recipes.recipe(id: recipeID)
        } else {
            recipe = nil
        }

        let quiet = args.has("quiet")

        print(Terminal.bold("Launching \(bottle.name)"))
        if let recipe {
            print(Terminal.dim("  recipe: \(recipe.id) (\(recipe.status.displayName))"))
        }

        let game = try runner.launch(
            bottle: bottle,
            recipe: recipe,
            options: .init(extraArguments: args.passthrough, debug: args.has("debug"))
        ) { output in
            if !quiet { print(output, terminator: "") }
        }

        print(Terminal.dim("  log: \(game.logURL.path)"))
        print(Terminal.dim("  pid: \(game.process.pid) — close the game to return to the terminal"))
        let status = game.process.wait()
        Terminal.clearProgress()
        print("")
        if status == 0 {
            print(Terminal.green("Game exited normally."))
        } else {
            print(Terminal.yellow("Game exited with status \(status)."))
        }

        let log = (try? LogStore.read(game.logURL)) ?? ""
        for hint in WineRunner.diagnose(log: log) {
            print(Terminal.cyan("hint: ") + hint)
        }
        return status == 0 ? 0 : 1
    }

    // MARK: - logs

    private func logsCommand(_ args: Arguments) throws -> Int32 {
        guard let query = args.positional.dropFirst().first else {
            throw SommelierError.io("usage: sommelier logs <id|name> [--list] [--path] [--tail N] [--follow]")
        }
        guard let bottle = store.find(query) else {
            throw SommelierError.bottleNotFound(query)
        }
        let files = LogStore.files(bottleID: bottle.id)
        guard !files.isEmpty else {
            print("No logs for \(bottle.name) yet.")
            return 0
        }
        if args.has("list") {
            for file in files {
                print(file.path)
            }
            return 0
        }
        guard let latest = files.first else { return 0 }
        if args.has("path") {
            print(latest.path)
            return 0
        }
        if args.has("follow") {
            var offset: UInt64 = 0
            while true {
                if let handle = try? FileHandle(forReadingFrom: latest) {
                    handle.seek(toFileOffset: offset)
                    let data = handle.readDataToEndOfFile()
                    offset += UInt64(data.count)
                    try? handle.close()
                    if !data.isEmpty { print(String(decoding: data, as: UTF8.self), terminator: "") }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        let lines = Int(args.value("tail") ?? "80") ?? 80
        print(Terminal.dim("# \(latest.path)"))
        print(LogStore.tail(latest, lines: lines))
        return 0
    }

    // MARK: - dxvk

    private func dxvkCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "install"
        guard action == "install" else {
            throw SommelierError.io("usage: sommelier dxvk install <id|name>")
        }
        guard let query = subcommands.dropFirst().first, let bottle = store.find(query) else {
            throw SommelierError.io("usage: sommelier dxvk install <id|name>")
        }
        let runtime = try runtimes.requireRuntime(bottle.runtimeID)
        _ = try runner.installDXVK(bottle: bottle, runtime: runtime, progress: { fraction, message in
            Terminal.progress(message, fraction: fraction)
        }, log: { line in
            print(Terminal.dim("  " + line))
        })
        Terminal.clearProgress()
        print(Terminal.green("✓ DXVK installed into \(bottle.name); renderer set to DXVK."))
        return 0
    }

    // MARK: - winetricks

    /// Direct escape hatch for fixes that are not in a recipe yet.
    private func winetricksCommand(_ args: Arguments) throws -> Int32 {
        let positional = Array(args.positional.dropFirst())
        guard positional.count >= 2 else {
            throw SommelierError.io("usage: sommelier winetricks <id|name> <verb> [verb…]")
        }
        guard let bottle = store.find(positional[0]) else {
            throw SommelierError.bottleNotFound(positional[0])
        }
        let verbs = Array(positional.dropFirst())
        let runtime = try runtimes.requireRuntime(bottle.runtimeID)
        try runner.ensurePrefix(bottle: bottle, runtime: runtime) { line in
            print(line, terminator: line.hasSuffix("\n") ? "" : "\n")
        }
        let result = try WinetricksManager().run(
            verbs: verbs,
            bottle: bottle,
            runtime: runtime,
            log: { print($0, terminator: "") }
        )
        guard result.succeeded else {
            throw SommelierError.commandFailed(
                executable: "winetricks \(verbs.joined(separator: " "))",
                exitCode: result.exitCode,
                output: result.output
            )
        }
        print(Terminal.green("✓ winetricks \(verbs.joined(separator: " ")) completed"))
        return 0
    }

    // MARK: - stores


    // MARK: - graphics engine


    private func steamCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        guard subcommands.first == "details", let appID = subcommands.dropFirst().first else {
            Terminal.error("usage: sommelier steam details <appid>")
            return 2
        }
        do {
            let details = try SteamStoreClient.fetch(appID: appID)
            print("name: \(details.name ?? "?")")
            print("description: \(details.shortDescription ?? "")")
            print("developer: \(details.developerLine)")
            print("genres: \(details.genreNames.joined(separator: ", "))")
            print("cover: \(details.coverURL?.absoluteString ?? "")")
            return 0
        } catch {
            Terminal.error("steam details failed: \(error)")
            return 1
        }
    }

    private func graphicsCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "status"
        let manager = GraphicsEngineManager()
        switch action {
        case "status":
            if let runtime = manager.installedRuntime() {
                print("Metal Engine (DXMT): installed")
                print("  runtime: \(runtime.id) (\(runtime.version))")
                print("  path:    \(runtime.installPath)")
            } else {
                print("Metal Engine (DXMT): not installed")
            }
            return 0
        case "install":
            let runtime = try manager.install(progress: { update in
                if let fraction = update.fraction {
                    print(String(format: "  %@ %.0f%%", update.message, fraction * 100))
                } else {
                    print("  \(update.message)")
                }
            }, log: { line in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { print(trimmed) }
            })
            print("Installed \(runtime.displayName) (\(runtime.id)).")
            print("Use it from Stores, or set the Steam bottle's renderer to dxmt.")
            return 0
        default:
            Terminal.error("unknown graphics action '\(action)'. Use status or install.")
            return 2
        }
    }

    private func storeCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "list"
        switch action {
        case "list":
            let definitions = StoreCatalog.all
            if args.has("json") {
                printJSON(definitions.map { definition -> [String: String] in
                    let installed = storeManager.bottle(for: definition.kind)?.id ?? ""
                    return [
                        "kind": definition.kind.rawValue,
                        "name": definition.kind.displayName,
                        "support": definition.support.label,
                        "bottle": installed,
                    ]
                })
                return 0
            }
            print(Terminal.bold("Stores"))
            for definition in definitions {
                let badge: String
                switch definition.support {
                case .supported: badge = Terminal.green("●")
                case .planned: badge = Terminal.dim("○")
                }
                let installed = storeManager.bottle(for: definition.kind)
                let status = installed.map { "installed [\($0.id)]" } ?? definition.support.label
                print("  \(badge) \(definition.kind.displayName.padding(toLength: 14, withPad: " ", startingAt: 0)) \(status)")
                print(Terminal.dim("     \(definition.tagline)"))
            }
            return 0

        case "install":
            guard let raw = subcommands.dropFirst().first, let kind = StoreKind(rawValue: raw) else {
                throw SommelierError.io("usage: sommelier store install <steam>")
            }
            let runtime = try resolveRuntime(args)
            let bottle = try storeManager.install(
                kind,
                runtime: runtime,
                progress: { progress in
                    if let fraction = progress.fraction {
                        Terminal.progress(progress.message, fraction: fraction)
                    } else {
                        Terminal.clearProgress()
                        print("  \(progress.message)")
                    }
                },
                log: { line in
                    if args.has("verbose") {
                        print(Terminal.dim(line), terminator: line.hasSuffix("\n") ? "" : "\n")
                    }
                }
            )
            Terminal.clearProgress()
            print(Terminal.green("✓ \(kind.displayName) installed [\(bottle.id)]"))
            print("  Open it with: sommelier store open \(kind.rawValue)")
            return 0

        case "open":
            guard let raw = subcommands.dropFirst().first, let kind = StoreKind(rawValue: raw) else {
                throw SommelierError.io("usage: sommelier store open <steam>")
            }
            guard let bottle = storeManager.bottle(for: kind) else {
                throw SommelierError.io("\(kind.displayName) is not installed. Run: sommelier store install \(kind.rawValue)")
            }
            let runtime = try runtimes.requireRuntime(bottle.runtimeID)
            print(Terminal.bold("Opening \(kind.displayName)"))
            let game = try storeManager.launchUI(bottle: bottle, runtime: runtime) { output in
                if args.has("verbose") { print(output, terminator: "") }
            }
            print(Terminal.dim("  log: \(game.logURL.path)"))
            print(Terminal.dim("  pid: \(game.process.pid) — Ctrl-C to stop"))
            let status = game.process.wait()
            return status == 0 ? 0 : 1

        case "games":
            guard let raw = subcommands.dropFirst().first, let kind = StoreKind(rawValue: raw) else {
                throw SommelierError.io("usage: sommelier store games <steam>")
            }
            guard let bottle = storeManager.bottle(for: kind) else {
                throw SommelierError.io("\(kind.displayName) is not installed.")
            }
            let games = storeManager.installedGames(in: bottle)
            if args.has("json") {
                printJSON(games)
                return 0
            }
            if games.isEmpty {
                print("No games installed by \(kind.displayName) yet.")
                print(Terminal.dim("Open the store, sign in, and install a game — it will appear here."))
                return 0
            }
            print(Terminal.bold("\(kind.displayName) games (\(games.count))"))
            for game in games {
                let mark = game.isInstalled ? Terminal.green("●") : Terminal.yellow("○")
                print("  \(mark) \(game.name)  \(Terminal.dim("appid \(game.appID)"))")
            }
            return 0

        case "play":
            let positional = Array(subcommands.dropFirst())
            guard positional.count >= 2,
                  let kind = StoreKind(rawValue: positional[0]),
                  let bottle = storeManager.bottle(for: kind) else {
                throw SommelierError.io("usage: sommelier store play <steam> <appid>")
            }
            let games = storeManager.installedGames(in: bottle)
            guard let game = games.first(where: { $0.appID == positional[1] })
                ?? games.first(where: { $0.name.lowercased() == positional[1].lowercased() }) else {
                throw SommelierError.io("No installed game matches '\(positional[1])'. Run `sommelier store games \(kind.rawValue)`.")
            }
            let runtime = try runtimes.requireRuntime(bottle.runtimeID)
            print("Launching \(game.name) through \(kind.displayName)…")
            let running = try storeManager.play(game, in: bottle, runtime: runtime) { output in
                if args.has("verbose") { print(output, terminator: "") }
            }
            print(Terminal.dim("  log: \(running.logURL.path)"))
            let status = running.process.wait()
            return status == 0 ? 0 : 1

        case "repair":
            guard let raw = subcommands.dropFirst().first, let kind = StoreKind(rawValue: raw) else {
                throw SommelierError.io("usage: sommelier store repair <steam>")
            }
            guard let bottle = storeManager.bottle(for: kind) else {
                throw SommelierError.io("\(kind.displayName) is not installed.")
            }
            let runtime = try runtimes.requireRuntime(bottle.runtimeID)
            try storeManager.prepareSteam(bottle: bottle, runtime: runtime) { line in
                print(Terminal.dim(line))
            }
            print(Terminal.green("✓ \(kind.displayName) UI shim and update lock re-applied"))
            return 0

        default:
            throw SommelierError.io("unknown store subcommand '\(action)'. Try list, install, open, games, play, repair.")
        }
    }

    // MARK: - updates

    private func updateCommand(_ subcommands: [String], _ args: Arguments) throws -> Int32 {
        let action = subcommands.first ?? "check"
        let updater = Updater()

        if args.has("json"), action == "check" {
            if let release = try updater.check() {
                printJSON(release)
            } else {
                printJSON(["version": updater.currentVersion, "status": "up-to-date"])
            }
            return 0
        }

        switch action {
        case "script":
            try AppPaths.ensureDirectories()
            let output = args.value("path").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
                ?? AppPaths.updates.appendingPathComponent("install-update.sh")
            try UpdateInstaller.scriptText.write(to: output, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: output.path)
            print(output.path)
            return 0

        case "check":
            print("Current version: \(updater.currentVersion)")
            print("Repository:      \(updater.repository)")
            guard let release = try updater.check() else {
                print(Terminal.green("✓ Up to date"))
                return 0
            }
            print(Terminal.bold("Update available: \(release.version)"))
            print("  size:  \(String(format: "%.1f", release.sizeMB)) MB")
            print("  page:  \(release.pageURL.absoluteString)")
            if !release.notes.isEmpty {
                print("")
                print(release.notes.prefix(1200))
            }
            print("")
            print(Terminal.dim("Download and stage with: sommelier update download"))
            return 0

        case "download":
            print("Current version: \(updater.currentVersion)")
            print("Repository:      \(updater.repository)")
            guard let release = try updater.check() else {
                print(Terminal.green("✓ Up to date"))
                return 0
            }
            var lastPercent = -1
            let zip = try updater.download(release) { progress in
                if let fraction = progress.fraction {
                    let percent = Int(fraction * 100)
                    if percent != lastPercent {
                        lastPercent = percent
                        Terminal.progress("Downloading \(release.version)", fraction: fraction)
                    }
                }
            }
            Terminal.clearProgress()
            let app = try updater.stage(zip: zip, release: release)
            print(Terminal.green("✓ Downloaded and verified \(release.version)"))
            print("  zip:   \(zip.path)")
            print("  app:   \(app.path)")
            print(Terminal.dim("The app installs this staged bundle when you press Restart & Update."))
            return 0

        default:
            throw SommelierError.io("unknown update subcommand '\(action)'. Try check or download.")
        }
    }

    // MARK: - selftest

    private func selfTestCommand(_ args: Arguments) throws -> Int32 {
        var failures = 0
        func check(_ name: String, _ body: () throws -> String) {
            do {
                let detail = try body()
                print("  \(Terminal.green("✓")) \(name.padding(toLength: 30, withPad: " ", startingAt: 0))\(detail)")
            } catch {
                failures += 1
                print("  \(Terminal.red("✗")) \(name.padding(toLength: 30, withPad: " ", startingAt: 0))\(errorText(error))")
            }
        }

        print(Terminal.bold("Sommelier self test"))
        check("Application Support") {
            try AppPaths.ensureDirectories()
            return AppPaths.home.path
        }

        guard let runtime = runtimes.defaultRuntime() else {
            print("  \(Terminal.red("✗")) no runtime installed; run `sommelier runtimes install latest` first")
            return 1
        }

        var binary: URL?
        check("Wine loader") {
            let found = try runtime.wineBinary()
            binary = found
            return found.path
        }
        check("Wine version") {
            guard let binary else { throw SommelierError.invalidRuntime("no loader") }
            let result = try ProcessRunner.run(binary, arguments: ["--version"], timeout: 60)
            guard result.succeeded else { throw SommelierError.commandFailed(executable: "wine", exitCode: result.exitCode, output: result.output) }
            return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let binary {
            let bottle = Bottle(
                id: "selftest-\(String(UUID().uuidString.prefix(6)).lowercased())",
                name: "Sommelier Self Test",
                game: GameTarget(executablePath: "/nonexistent-game.exe"),
                runtimeID: runtime.id
            )
            defer {
                runner.shutdown(bottle: bottle, runtime: runtime)
                try? FileManager.default.removeItem(at: bottle.directoryURL)
                try? FileManager.default.removeItem(at: AppPaths.logDirectory(bottleID: bottle.id))
            }
            check("Prefix creation") {
                try runner.ensurePrefix(bottle: bottle, runtime: runtime)
                return bottle.prefixURL.path
            }
            check("Run a Windows command") {
                let environment = runner.environment(for: bottle, runtime: runtime, renderer: .wined3d, extraEnvironment: [:], debug: false)
                let result = try ProcessRunner.run(
                    binary,
                    arguments: ["cmd", "/c", "echo sommelier-selftest"],
                    environment: environment,
                    timeout: 120
                )
                guard result.output.contains("sommelier-selftest") else {
                    throw SommelierError.commandFailed(executable: "wine cmd", exitCode: result.exitCode, output: result.output)
                }
                return "cmd.exe responded"
            }
        }

        print("")
        print(failures == 0 ? Terminal.green("All checks passed.") : Terminal.red("\(failures) check(s) failed."))
        if args.has("json") {
            printJSON(["failures": String(failures), "runtime": runtime.id])
        }
        return failures == 0 ? 0 : 1
    }

    // MARK: - helpers

    private func resolveRuntime(_ args: Arguments) throws -> WineRuntime {
        if let id = args.value("runtime") {
            guard let runtime = runtimes.runtime(id: id) else {
                throw SommelierError.runtimeNotInstalled(id)
            }
            return runtime
        }
        guard let runtime = runtimes.defaultRuntime() else {
            throw SommelierError.io("No Wine runtime installed. Run: sommelier runtimes install latest")
        }
        return runtime
    }

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    // MARK: - help

    private func printHelp() {
        print("""
        \(Terminal.bold("Sommelier \(Self.version)")) — a wine cellar for Windows games on Apple Silicon.

        \(Terminal.bold("GETTING STARTED"))
          sommelier doctor                     Check macOS, Rosetta, Metal and runtimes
          sommelier runtimes install latest    Download a free Wine runtime (~226 MB)
          sommelier scan                       Find games in your Steam library
          sommelier play --exe <game.exe>      Create a bottle and launch a game

        \(Terminal.bold("GAMES AND BOTTLES"))
          sommelier play --exe <exe> [--name <name>] [--recipe <id>] [--renderer dxvk|wined3d|d3dmetal]
          sommelier run <id|name> [--debug] [-- <game arguments>]
          sommelier bottles list
          sommelier bottles show <id|name>
          sommelier bottles delete <id|name> [--yes]
          sommelier logs <id|name> [--tail 80] [--follow] [--path] [--list]

        \(Terminal.bold("RUNTIMES AND COMPONENTS"))
          sommelier runtimes list
          sommelier runtimes available
          sommelier runtimes install <id|latest>
          sommelier runtimes add <name> <path> [--kind wine|gptk|crossover]
          sommelier runtimes remove <id>
          sommelier dxvk install <id|name>
          sommelier winetricks <id|name> <verb> [verb…]

        \(Terminal.bold("STORES"))
          sommelier store list
          sommelier store install steam
          sommelier store open steam
          sommelier store games steam
          sommelier store play steam <appid>
          sommelier store repair steam

        \(Terminal.bold("RECIPES"))
          sommelier recipes list
          sommelier recipes show <id>
          sommelier recipes validate [file…]

        \(Terminal.bold("GRAPHICS ENGINE"))
          sommelier graphics status
          sommelier graphics install             Wine 10 + DXMT for Unity 6/D3D11.1 games

        \(Terminal.bold("UPDATES"))
          sommelier update check [--json]
          sommelier update download
          sommelier update script [--path file]

        \(Terminal.bold("DIAGNOSTICS"))
          sommelier selftest                   End-to-end check of the Wine stack
          sommelier doctor --json              Machine-readable health report

        \(Terminal.dim("Sommelier never downloads games and never ships Wine. Wine is LGPL-2.1+."))
        """)
    }
}

/// Shape used for `runtimes available --json`.
struct AvailableRuntimeJSON: Encodable {
    let id: String
    let name: String
    let version: String
    let arch: String
    let sizeMB: Int
    let url: String
    let sha256: String
    let license: String

    init(catalog: CatalogRuntime) {
        id = catalog.id
        name = catalog.displayName
        version = catalog.version
        arch = catalog.arch.rawValue
        sizeMB = catalog.sizeMB
        url = catalog.url.absoluteString
        sha256 = catalog.sha256
        license = catalog.license
    }
}
