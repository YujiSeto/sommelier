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

test("Bundled Steam CEF shim matches its pinned checksum") {
    let url = try StoreManager().wrapperBinary()
    checkEqual(url.lastPathComponent, "steamwebhelper.exe", "shim file name")
    checkEqual(try Hashing.sha256(ofFileAt: url), StoreManager.steamWrapperSHA256, "shim checksum")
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
