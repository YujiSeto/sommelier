import Darwin
import Foundation
import SommelierKit

// A dependency-free test runner: XCTest needs a full Xcode installation, while
// Sommelier is buildable with the Command Line Tools alone.
//
//   swift run sommelier-tests

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: UInt = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("  ✗ \(message)  (line \(line))")
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, line: UInt = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("  ✗ \(message): expected \(expected), got \(actual)  (line \(line))")
    }
}

func test(_ name: String, _ body: () throws -> Void) {
    print("• \(name)")
    do {
        try body()
    } catch {
        failures += 1
        print("  ✗ threw: \((error as? SommelierError)?.description ?? error.localizedDescription)")
    }
}

// MARK: - Sandbox

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let sandbox = repoRoot.appendingPathComponent(".tmp/test-home-\(UUID().uuidString.prefix(6))")
try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
setenv("SOMMELIER_HOME", sandbox.path, 1)
unsetenv("SOMMELIER_RECIPES")

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

@discardableResult
func makeExecutable(_ url: URL, contents: String = "#!/bin/sh\nexit 0\n") throws -> URL {
    try write(contents, to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

func makeFakeRuntime(in root: URL) throws -> WineRuntime {
    let binary = root.appendingPathComponent("Fake.app/Contents/Resources/wine/bin/wine")
    try makeExecutable(binary)
    return WineRuntime(
        id: "fake-runtime",
        displayName: "Fake Wine",
        version: "test",
        kind: .wine,
        arch: .x86_64,
        installPath: root.appendingPathComponent("Fake.app").path
    )
}

func makeGameFile(in directory: URL, named name: String, bytes: Int = 1024) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent(name)
    try Data(repeating: 0x4D, count: bytes).write(to: url)
    return url
}

// MARK: - Hashing

test("SHA-256 matches a known vector") {
    let file = sandbox.appendingPathComponent("hash.txt")
    try write("abc", to: file)
    checkEqual(
        try Hashing.sha256(ofFileAt: file),
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "sha256(abc)"
    )
}

// MARK: - Text parsing

test("EnvironmentText parses and formats KEY=value lines") {
    let text = """
    # comment
    FOO=bar
    BAZ = qux

    INVALID_LINE
    EMPTY=
    """
    let parsed = EnvironmentText.parse(text)
    checkEqual(parsed["FOO"], "bar", "FOO")
    checkEqual(parsed["BAZ"], "qux", "BAZ trims whitespace")
    checkEqual(parsed["EMPTY"], "", "EMPTY is allowed")
    check(parsed["INVALID_LINE"] == nil, "lines without = are ignored")
    checkEqual(EnvironmentText.format(["B": "2", "A": "1"]), "A=1\nB=2", "format sorts keys")
}

test("VDF reads library paths from nested braces") {
    let text = """
    "libraryfolders"
    {
        "0"
        {
            "path"    "/Users/me/Library/Application Support/Steam"
        }
        "1"
        {
            "path"    "/Volumes/Games"
        }
    }
    """
    checkEqual(VDF.values(for: "path", in: text).count, 2, "two library paths")
    let pairs = VDF.pairs(in: text)
    checkEqual(pairs["path"], "/Users/me/Library/Application Support/Steam", "first path pair")
}

test("Slugification produces kebab-case") {
    checkEqual("Hollow Knight: Silksong!".slugified, "hollow-knight-silksong", "slug")
    checkEqual("---".slugified, "untitled", "empty slug fallback")
}

// MARK: - Runtimes

test("WineRuntime finds the loader inside an app bundle") {
    let root = sandbox.appendingPathComponent("runtimes")
    let runtime = try makeFakeRuntime(in: root)
    let binary = try runtime.wineBinary()
    check(binary.path.hasSuffix("Contents/Resources/wine/bin/wine"), "loader path")
    check(FileManager.default.isExecutableFile(atPath: binary.path), "loader is executable")
}

test("WineRuntime rejects an installation without a loader") {
    let runtime = WineRuntime(
        id: "missing",
        displayName: "Missing",
        version: "0",
        kind: .custom,
        arch: .x86_64,
        installPath: sandbox.appendingPathComponent("does-not-exist").path
    )
    do {
        _ = try runtime.wineBinary()
        check(false, "expected an error")
    } catch {
        check(error is SommelierError, "throws SommelierError")
    }
}

test("RuntimeManager discovers installed runtime metadata") {
    try AppPaths.ensureDirectories()
    let runtime = WineRuntime(
        id: "test-runtime",
        displayName: "Test Wine",
        version: "1.2.3",
        kind: .wine,
        arch: .x86_64,
        installPath: sandbox.appendingPathComponent("wine").path
    )
    let metadata = AppPaths.runtimeDirectory(id: runtime.id).appendingPathComponent("runtime.json")
    try JSONCoding.write(runtime, to: metadata)

    let manager = RuntimeManager()
    let installed = manager.installed()
    check(installed.contains { $0.id == runtime.id }, "runtime is listed")
    checkEqual(manager.defaultRuntime()?.id, runtime.id, "default runtime")
    try manager.remove(id: runtime.id)
    check(!manager.installed().contains { $0.id == runtime.id }, "removed runtime is gone")
}

test("Catalog pins a full SHA-256 and an https source") {
    checkEqual(RuntimeCatalog.wineDevel1121.sha256.count, 64, "wine sha256 length")
    checkEqual(RuntimeCatalog.wineDevel1121.url.scheme, "https", "wine url scheme")
    checkEqual(ComponentCatalog.dxvkMacOS.sha256.count, 64, "dxvk sha256 length")
}

// MARK: - Recipes

test("Bundled recipes are valid and unique") {
    let directory = repoRoot.appendingPathComponent("Resources/recipes")
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "json" }
    check(files.count >= 8, "expected the starter recipe set, found \(files.count)")

    let store = RecipeStore(searchPaths: [directory])
    let (recipes, issues) = store.load()
    check(issues.isEmpty, "no recipe issues: \(issues.map(\.message))")
    checkEqual(recipes.count, files.count, "every recipe loads")
    check(Set(recipes.map(\.id)).count == recipes.count, "ids are unique")
    check(recipes.contains { $0.id == "pizza-tower" }, "pizza-tower present")
    check(recipes.contains { $0.status == .unverified }, "honest unverified entries exist")
}

test("RecipeStore reports invalid recipes and lets user recipes override") {
    let base = sandbox.appendingPathComponent("recipes/base")
    let override = sandbox.appendingPathComponent("recipes/override")

    var valid = Recipe(id: "test-game", title: "Test Game", aliases: ["Test Alias"], steamAppID: 42, steps: [
        RecipeStep(type: .env, name: "FOO", value: "1")
    ])
    valid.summary = "base"
    try JSONCoding.write(valid, to: base.appendingPathComponent("test-game.json"))

    var replacement = valid
    replacement.title = "Override Title"
    try JSONCoding.write(replacement, to: override.appendingPathComponent("test-game.json"))

    try write(
        #"{"schemaVersion":1,"id":"Bad ID","title":"x","status":"unverified","steps":[]}"#,
        to: base.appendingPathComponent("invalid.json")
    )

    let store = RecipeStore(searchPaths: [base, override])
    let (recipes, issues) = store.load()
    checkEqual(issues.count, 1, "one invalid recipe reported")
    checkEqual(recipes.count, 1, "only the valid id remains")
    checkEqual(recipes.first?.title, "Override Title", "later path wins")
    checkEqual(store.match(gameName: "Test Alias")?.id, "test-game", "match by alias")
    checkEqual(store.match(gameName: "whatever", appID: "42")?.id, "test-game", "match by app id")
    checkEqual(store.match(gameName: "Override Title")?.id, "test-game", "match by title")
}

test("Recipe validation rejects bad schema versions and empty ids") {
    let recipe = Recipe(schemaVersion: 2, id: "x", title: "X")
    do {
        try recipe.validate()
        check(false, "expected an error")
    } catch {
        check(error is SommelierError, "throws SommelierError")
    }

    do {
        try Recipe(id: "Bad ID", title: "X").validate()
        check(false, "expected an error")
    } catch {
        check(error is SommelierError, "rejects uppercase/space ids")
    }
}

test("Apply records env and DLL steps once, and persists them") {
    let store = BottleStore()
    let game = try makeGameFile(in: sandbox.appendingPathComponent("games/apply"), named: "Game.exe")
    let runtime = try makeFakeRuntime(in: sandbox.appendingPathComponent("runtimes-apply"))
    let bottle = try store.create(
        name: "Apply Test",
        game: GameTarget(executablePath: game.path),
        runtimeID: runtime.id
    )

    let recipe = Recipe(
        id: "apply-test",
        title: "Apply Test",
        steps: [
            RecipeStep(type: .env, name: "DXVK_HUD", value: "fps"),
            RecipeStep(type: .dllOverride, name: "xaudio2_7", value: "native,builtin"),
        ]
    )

    let runner = WineRunner()
    let updated = try runner.apply(recipe: recipe, to: bottle, runtime: runtime)
    checkEqual(updated.appliedSteps.count, 2, "two steps recorded")
    checkEqual(updated.environment["DXVK_HUD"], "fps", "env applied")
    checkEqual(updated.dllOverrides["xaudio2_7"], "native,builtin", "override applied")

    let reloaded = try store.load(id: bottle.id)
    checkEqual(reloaded.environment["DXVK_HUD"], "fps", "env persisted to bottle.json")

    let second = try runner.apply(recipe: recipe, to: reloaded, runtime: runtime)
    checkEqual(second.appliedSteps.count, 2, "steps are idempotent")
    try store.delete(id: bottle.id)
}

// MARK: - Bottles

test("BottleStore creates, finds, updates and deletes a bottle") {
    let store = BottleStore()
    let game = try makeGameFile(in: sandbox.appendingPathComponent("games/store"), named: "My Game.exe")
    let bottle = try store.create(
        name: "My Game",
        game: GameTarget(executablePath: game.path, source: .steam, appID: "123"),
        runtimeID: "fake"
    )
    checkEqual(bottle.id.count, 8, "short id")
    check(FileManager.default.fileExists(atPath: bottle.metadataURL.path), "metadata written")
    checkEqual(bottle.prefixURL.lastPathComponent, "prefix", "prefix path")

    checkEqual(store.find("My Game")?.id, bottle.id, "find by name")
    checkEqual(store.find(bottle.id)?.id, bottle.id, "find by id")

    let updated = try store.update(id: bottle.id) { $0.compat = .playable; $0.notes = "hi" }
    checkEqual(updated.compat, .playable, "update returns new value")
    checkEqual(try store.load(id: bottle.id).notes, "hi", "update persisted")

    try store.delete(id: bottle.id)
    checkEqual(store.list().count, 0, "delete removes the bottle")
}

test("Creating a bottle rejects a missing executable") {
    let store = BottleStore()
    do {
        _ = try store.create(
            name: "Bad",
            game: GameTarget(executablePath: sandbox.appendingPathComponent("nope.exe").path),
            runtimeID: "fake"
        )
        check(false, "expected an error")
    } catch {
        check(error is SommelierError, "throws SommelierError")
    }
}

// MARK: - Environment composition

test("Runner environment applies DXVK overrides and keeps WINEPREFIX authoritative") {
    let store = BottleStore()
    let game = try makeGameFile(in: sandbox.appendingPathComponent("games/env"), named: "Env.exe")
    let runtime = try makeFakeRuntime(in: sandbox.appendingPathComponent("runtimes-env"))
    var bottle = try store.create(
        name: "Env Test",
        game: GameTarget(executablePath: game.path),
        runtimeID: runtime.id
    )

    let system32 = bottle.prefixURL.appendingPathComponent("drive_c/windows/system32")
    try FileManager.default.createDirectory(at: system32, withIntermediateDirectories: true)
    for dll in ComponentInstaller.dxvkDLLs {
        try write("fake dll", to: system32.appendingPathComponent(dll))
    }
    check(ComponentInstaller().isInstalled(ComponentCatalog.dxvkMacOS, in: bottle), "DXVK detected")

    bottle.environment["MY_VAR"] = "1"
    let runner = WineRunner()
    let env = runner.environment(
        for: bottle,
        runtime: runtime,
        renderer: .auto,
        extraEnvironment: ["RECIPE_VAR": "yes"],
        debug: false
    )

    checkEqual(env["WINEPREFIX"], bottle.prefixURL.path, "WINEPREFIX")
    checkEqual(env["MY_VAR"], "1", "bottle env applied")
    checkEqual(env["RECIPE_VAR"], "yes", "recipe env applied")
    checkEqual(env["DXVK_ASYNC"], "1", "DXVK async enabled")
    checkEqual(env["MVK_CONFIG_LOG_LEVEL"], "0", "MoltenVK logging silenced")
    let overrides = env["WINEDLLOVERRIDES"] ?? ""
    check(overrides.contains("d3d11=native,builtin"), "d3d11 native override")
    check(overrides.contains("d3d10core=native,builtin"), "d3d10core native override")

    let wined3d = runner.environment(
        for: bottle,
        runtime: runtime,
        renderer: .wined3d,
        extraEnvironment: [:],
        debug: false
    )
    checkEqual(wined3d["WINEDLLOVERRIDES"], "d3d10core=builtin;d3d11=builtin", "WineD3D forces builtin")
    try store.delete(id: bottle.id)
}

// MARK: - Scanning

test("GameScanner ranks the real executable and skips redistributables") {
    let directory = sandbox.appendingPathComponent("games/scan")
    _ = try makeGameFile(in: directory, named: "Game.exe", bytes: 3_000_000)
    _ = try makeGameFile(in: directory, named: "UnityCrashHandler64.exe")
    _ = try makeGameFile(in: directory.appendingPathComponent("sub"), named: "launcher.exe")
    _ = try makeGameFile(in: directory.appendingPathComponent("redist"), named: "vc_redist.x64.exe")
    try write("readme", to: directory.appendingPathComponent("README.txt"))

    let found = GameScanner.executables(in: directory, preferredName: "Game").map(\.lastPathComponent)
    checkEqual(found.first, "Game.exe", "matching executable ranks first")
    check(found.contains("launcher.exe"), "launcher is kept")
    check(!found.contains("UnityCrashHandler64.exe"), "crash handler excluded")
    check(!found.contains("vc_redist.x64.exe"), "redistributable excluded")

    let scanned = GameScanner().scanDirectory(directory)
    checkEqual(scanned.count, 1, "one scanned game")
    checkEqual(scanned.first?.source, .manual, "manual source")
    checkEqual(scanned.first?.primaryExecutable?.hasSuffix("Game.exe"), true, "primary executable")
}

// MARK: - Logs

test("Game logs are written and tailed") {
    let log = try GameLog(bottleID: "log-test", header: ["header line"])
    log.append("first\nsecond\nthird\n")
    log.close()

    let latest = LogStore.latest(bottleID: "log-test")
    check(latest != nil, "log file exists")
    let text = LogStore.latestText(bottleID: "log-test")
    check(text.contains("header line"), "header present")
    check(text.contains("third"), "output present")
    checkEqual(LogStore.tail(latest!, lines: 1), "third", "tail returns the last line")
}

// MARK: - Doctor

test("Doctor produces a stable report") {
    let report = Doctor().run()
    check(!report.checks.isEmpty, "checks exist")
    check(report.checks.contains { $0.name == "macOS" }, "macOS check")
    check(report.checks.contains { $0.name == "Wine runtime" }, "runtime check")
    _ = report.isHealthy
}

// MARK: - Stores

test("Bottles written before store support still decode") {
    let store = BottleStore()
    let game = try makeGameFile(in: sandbox.appendingPathComponent("games/legacy"), named: "Legacy.exe")
    let bottle = try store.create(
        name: "Legacy",
        game: GameTarget(executablePath: game.path),
        runtimeID: "fake"
    )
    let data = try JSONCoding.encode(bottle)
    var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    object.removeValue(forKey: "store")
    let legacyData = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONCoding.decode(Bottle.self, from: legacyData)
    check(decoded.store == nil, "missing store key decodes as nil")
    check(!decoded.isStore, "legacy bottle is a game bottle")
    try store.delete(id: bottle.id)
}

test("Store catalog marks Steam supported and the rest planned") {
    checkEqual(StoreCatalog.definition(for: .steam).support, .supported, "Steam is supported")
    checkEqual(StoreCatalog.definition(for: .steam).installerURL?.scheme, "https", "Steam installer is https")
    check(StoreCatalog.all.contains { $0.support == .planned }, "other stores are explicitly planned")
    checkEqual(StoreCatalog.all.count, 4, "four stores defined")
}

test("Store bottle scans Steam manifests inside its prefix") {
    let store = BottleStore()
    let bottle = try store.createStoreBottle(kind: .steam, runtimeID: "fake")
    let steamapps = bottle.prefixURL.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps")
    try FileManager.default.createDirectory(at: steamapps, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
        at: steamapps.appendingPathComponent("common/Pizza Tower"),
        withIntermediateDirectories: true
    )

    let manifest = """
    "AppState"
    {
        "appid"       "2231450"
        "name"        "Pizza Tower"
        "installdir"  "Pizza Tower"
        "StateFlags"  "4"
    }
    """
    try write(manifest, to: steamapps.appendingPathComponent("appmanifest_2231450.acf"))
    try write(
        #""AppState" { "appid" "228980" "name" "Steamworks Common Redistributables" "installdir" "Steamworks Shared" }"#,
        to: steamapps.appendingPathComponent("appmanifest_228980.acf")
    )

    let games = StoreManager().installedGames(in: bottle)
    checkEqual(games.count, 1, "redistributables are skipped")
    checkEqual(games.first?.name, "Pizza Tower", "game name")
    checkEqual(games.first?.appID, "2231450", "app id")
    checkEqual(games.first?.isInstalled, true, "install directory exists")
    checkEqual(games.first?.store, .steam, "store kind")
    try store.delete(id: bottle.id)
}

test("Steam opening uses the main-window URL") {
    checkEqual(StoreManager.steamOpenURL, "steam://open/main", "Steam reopen URL")
}

test("Steam completeness rejects bootstrap-only installs") {
    let root = sandbox.appendingPathComponent("steam-complete")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("package"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("clientui"), withIntermediateDirectories: true)
    check(!StoreManager.isCompleteSteamInstall(at: root), "manifest missing is incomplete")
    try write("manifest", to: root.appendingPathComponent("package/steam_client_win32.installed"))
    check(StoreManager.isCompleteSteamInstall(at: root), "manifest + clientui is complete")
}

test("Bundled Steam CEF shim matches its pinned checksum") {
    let url = try StoreManager().wrapperBinary()
    checkEqual(url.lastPathComponent, "steamwebhelper.exe", "shim file name")
    checkEqual(try Hashing.sha256(ofFileAt: url), StoreManager.steamWrapperSHA256, "shim checksum")
}

// MARK: - Updates

test("Version comparison handles semantic versions") {
    checkEqual(Updater.compareVersions("0.2.0", "0.3.0"), .orderedAscending, "patch/minor")
    checkEqual(Updater.compareVersions("0.3.0", "0.3.0"), .orderedSame, "equal")
    checkEqual(Updater.compareVersions("v0.10.0", "0.9.9"), .orderedDescending, "numeric comparison")
    checkEqual(Updater.compareVersions("1.0.0", "1.0.0-beta"), .orderedDescending, "release beats beta")
    checkEqual(Updater.compareVersions("1.0.0-beta", "1.0.0-alpha"), .orderedDescending, "prerelease ordering")
}

test("Release parser reads a GitHub release and picks the app zip") {
    let digest = String(repeating: "a", count: 64)
    let json = """
    {
      "tag_name": "v0.4.0",
      "name": "Sommelier 0.4.0",
      "body": "Fixes and features",
      "html_url": "https://github.com/YujiSeto/sommelier/releases/tag/v0.4.0",
      "published_at": "2026-12-01T12:00:00Z",
      "assets": [
        { "name": "Sommelier-0.4.0.dmg", "browser_download_url": "https://example.com/app.dmg", "size": 2000000 },
        { "name": "Sommelier-0.4.0-macos-arm64.zip", "browser_download_url": "https://example.com/app.zip", "size": 1234567, "digest": "sha256:\(digest)" }
      ]
    }
    """
    let release = try ReleaseParser.parse(Data(json.utf8))
    checkEqual(release.version, "0.4.0", "version from tag")
    checkEqual(release.sha256, digest, "sha256")
    checkEqual(release.sizeBytes, 1_234_567, "size")
    checkEqual(release.downloadURL.absoluteString, "https://example.com/app.zip", "download url")
    check(release.notes.contains("Fixes"), "release notes")
}

test("Release parser rejects unsigned or non-app releases") {
    do {
        _ = try ReleaseParser.parse(Data(#"{"tag_name":"v9","html_url":"https://x","assets":[{"name":"Sommelier.zip","browser_download_url":"https://x/a.zip","size":1}]}"#.utf8))
        check(false, "expected missing checksum")
    } catch {
        check(error is ReleaseParseError, "throws ReleaseParseError")
    }

    do {
        _ = try ReleaseParser.parse(Data(#"{"tag_name":"v9","html_url":"https://x","assets":[{"name":"Sommelier.dmg","browser_download_url":"https://x/a.dmg","size":1,"digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]}"#.utf8))
        check(false, "expected no zip asset")
    } catch {
        check(error is ReleaseParseError, "throws ReleaseParseError")
    }
}

test("Release checksum fallback uses SHA256SUMS.txt") {
    let digest = String(repeating: "b", count: 64)
    let json = """
    {
      "tag_name": "v0.4.0",
      "html_url": "https://github.com/YujiSeto/sommelier/releases/tag/v0.4.0",
      "assets": [
        { "name": "Sommelier-0.4.0-macos-arm64.zip", "browser_download_url": "https://example.com/app.zip", "size": 1234 },
        { "name": "SHA256SUMS.txt", "browser_download_url": "https://example.com/SHA256SUMS.txt", "size": 100 }
      ]
    }
    """
    let data = Data(json.utf8)
    guard let assets = ReleaseParser.checksumAssets(from: data) else {
        check(false, "checksum assets should parse")
        return
    }
    checkEqual(assets.zipName, "Sommelier-0.4.0-macos-arm64.zip", "zip name")
    let sums = Data("\(digest)  ./Sommelier-0.4.0-macos-arm64.zip\n".utf8)
    checkEqual(ReleaseParser.sha256(for: assets.zipName, in: sums), digest, "sha from sums")
    let release = try ReleaseParser.parse(data, checksumOverride: digest)
    checkEqual(release.sha256, digest, "override used")
}

test("Update repository and installer script are sane") {
    check(Updater.isValidRepository("YujiSeto/sommelier"), "valid repo")
    check(!Updater.isValidRepository("sommelier"), "rejects repo without owner")
    check(!Updater.isValidRepository("a/b/c"), "rejects extra path")

    let script = UpdateInstaller.scriptText
    check(script.contains("while kill -0"), "waits for the app to exit")
    check(script.contains("ditto \"$STAGED\" \"$TARGET\""), "copies the staged app")
    check(script.contains("xattr -dr com.apple.quarantine"), "clears quarantine")
    check(script.contains("/usr/bin/open \"$TARGET\""), "relaunches")
}

test("DXMT renderer is exposed for Unity 6 games") {
    checkEqual(Renderer.dxmt.displayName, "DXMT (Direct3D 11 → Metal)", "DXMT label")
    check(Renderer.dxmt.explanation.contains("11_1"), "explains feature level 11_1")
}

test("Metal engine layout exposes its root") {
    let root = sandbox.appendingPathComponent("engine-layout")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("engine/bin"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("renderers/dxmt/wine"), withIntermediateDirectories: true)
    let runtime = WineRuntime(
        id: "test-engine", displayName: "Test engine", version: "10.0",
        kind: .custom, arch: .x86_64, installPath: root.appendingPathComponent("engine").path
    )
    checkEqual(runtime.graphicsEngineRoot?.lastPathComponent, "engine-layout", "engine root")
}

test("Tested catalog has a verified R.E.P.O. entry") {
    check(GameCatalog.games.contains { $0.steamAppID == "3241660" && $0.status == .verified }, "R.E.P.O. verified")
    check(GameCatalog.games.allSatisfy { !$0.steamAppID.isEmpty && $0.engine == .metal }, "catalog entries are DXMT")
    checkEqual(GameCatalog.games.count, 7, "catalog size")
}

test("Doctor fixes are actionable") {
    let fix = DoctorFix(kind: .installMetalEngine, label: "Install Metal Engine")
    checkEqual(fix.label, "Install Metal Engine", "fix label")
    check(fix.kind == .installMetalEngine, "fix kind")
}

test("Steam storefront details decode") {
    let json = """
    {"3241660":{"success":true,"data":{"name":"R.E.P.O.","short_description":"Co-op horror","developers":["semiwork"],"publishers":["semiwork"],"genres":[{"id":"1","description":"Action"}],"release_date":{"date":"Feb 26, 2025"},"platforms":{"windows":true,"mac":false,"linux":false},"header_image":"https://example.com/header.jpg","screenshots":[{"id":0,"path_thumbnail":"https://example.com/t.jpg","path_full":"https://example.com/f.jpg"}]}}}
    """
    let details = try SteamStoreClient.decode(Data(json.utf8), appID: "3241660")
    checkEqual(details.name, "R.E.P.O.", "store name")
    checkEqual(details.genreNames, ["Action"], "store genres")
    check(details.coverURL != nil, "constructed cover URL")
}

test("Graphics recommendation uses the display size") {
    let rec = GraphicsRecommendation.current(displaySize: CGSize(width: 1800, height: 1169))
    checkEqual(rec.resolution, "1800×1169", "resolution")
    check(rec.summary.contains("Fullscreen"), "fullscreen advice")
}

test("Info.plist declares microphone usage") {
    let url = repoRoot.appendingPathComponent("packaging/Info.plist")
    let text = String(data: try Data(contentsOf: url), encoding: .utf8) ?? ""
    check(text.contains("NSMicrophoneUsageDescription"), "microphone usage description")
}

test("Version constant matches the bundle manifest") {
    let url = repoRoot.appendingPathComponent("packaging/Info.plist")
    let data = try Data(contentsOf: url)
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    checkEqual(plist?["CFBundleShortVersionString"] as? String, SommelierVersion.current, "Info.plist version")
    checkEqual(plist?["SommelierGitHubRepository"] as? String, "YujiSeto/sommelier", "repository key")
}

// MARK: - Summary

print("")
if failures == 0 {
    print("✓ \(checks) checks passed")
} else {
    print("✗ \(failures) failure(s) out of \(checks) checks")
}

try? FileManager.default.removeItem(at: sandbox)
exit(failures == 0 ? 0 : 1)
