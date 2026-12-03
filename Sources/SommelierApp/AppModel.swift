import AppKit
import Foundation
import SommelierKit
import SwiftUI
import AVFoundation

/// Observable state for the app. All Wine work happens off the main queue; the
/// model publishes updates back on it.
final class AppModel: ObservableObject {
    enum Section: String, CaseIterable, Identifiable {
        case library
        case catalog
        case stores
        case runtimes
        case recipes
        case doctor

        var id: String { rawValue }

        var title: String {
            switch self {
            case .library: return "Library"
            case .catalog: return "Catalog"
            case .stores: return "Stores"
            case .runtimes: return "Runtimes"
            case .recipes: return "Recipes"
            case .doctor: return "Doctor"
            }
        }

        var icon: String {
            switch self {
            case .library: return "square.grid.2x2"
            case .catalog: return "sparkles.rectangle.stack"
            case .stores: return "storefront"
            case .runtimes: return "shippingbox"
            case .recipes: return "book.closed"
            case .doctor: return "stethoscope"
            }
        }
    }

    @Published var section: Section = .catalog
    @Published var bottles: [Bottle] = []
    @Published var runtimes: [WineRuntime] = []
    @Published var recipes: [Recipe] = []
    @Published var recipeIssues: [RecipeLoadIssue] = []
    @Published var doctorReport: DoctorReport?
    @Published var selectedBottleID: String?
    @Published var runningBottleID: String?
    @Published var logText: String = ""
    @Published var statusMessage: String = ""
    @Published var errorMessage: String?

    @Published var installingRuntimeID: String?
    @Published var installProgress: Double = 0
    @Published var installMessage: String = ""
    @Published var installingDXVKFor: String?
    @Published var installingMetalEngine = false
    @Published var metalEngineProgress: Double?
    @Published var metalEngineMessage = ""
    @Published var metalEngineInstalled = false
    @Published var catalogSearch = ""
    @Published var isSettingUp = false
    @Published var setupProgress: Double = 0
    @Published var setupMessage = ""
    @Published var setupError: String?
    @Published var doctorFixMessage = ""

    var catalogSetupNeeded: Bool {
        runtimes.isEmpty || steamBottle == nil || !metalEngineInstalled
    }

    func catalogGameInstalled(_ game: CatalogGame) -> Bool {
        storeGames.contains { $0.appID == game.steamAppID && $0.isInstalled }
    }
    @Published var microphoneStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)

    @Published var scannedGames: [ScannedGame] = []
    @Published var isScanning = false
    @Published var showingAddGame = false
    @Published var lastExitStatus: Int32?

    @Published var storeGames: [StoreGame] = []
    @Published var selectedStoreGameID: String?
    @Published var storeDetails: [String: SteamAppDetails] = [:]
    @Published var installingStore: StoreKind?
    @Published var storeInstallFraction: Double?
    @Published var storeInstallMessage = ""

    // Updates
    @Published var updateAvailable: AppRelease?
    @Published var stagedUpdate: URL?
    @Published var isCheckingForUpdates = false
    @Published var isDownloadingUpdate = false
    @Published var updateDownloadProgress: Double = 0
    @Published var updateStatus = ""
    @Published var updateError: String?
    @Published var autoCheckUpdates: Bool = (UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoCheckUpdates, forKey: "autoCheckUpdates") }
    }
    @Published var autoDownloadUpdates: Bool = (UserDefaults.standard.object(forKey: "autoDownloadUpdates") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoDownloadUpdates, forKey: "autoDownloadUpdates") }
    }

    let store = BottleStore()
    let runtimesManager = RuntimeManager()
    let recipeStore = RecipeStore()
    let scanner = GameScanner()
    let runner = WineRunner()
    let storeManager = StoreManager()

    private var loadingStoreDetails = Set<String>()
    private var runningProcess: RunningProcess?
    private var storeProcess: RunningProcess?
    private var activationObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    init() {
        refresh()
        if !installedStoreGames.isEmpty {
            section = .library
            selectedStoreGameID = installedStoreGames.first?.id
        }
        scanGames()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            self.checkForUpdates()
        }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshStoreGames()
        }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.shutdownForQuit()
        }
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
    }

    var appVersion: String { SommelierVersion.display }

    // MARK: - Updates

    /// Checks GitHub Releases. A background check is silent on failure; a manual
    /// check reports the result in the UI.
    func checkForUpdates(force: Bool = false) {
        guard !isCheckingForUpdates else { return }
        if !force, !autoCheckUpdates { return }
        if !force,
           let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date,
           Date().timeIntervalSince(last) < 24 * 60 * 60 {
            return
        }

        isCheckingForUpdates = true
        updateError = nil
        updateStatus = force ? "Checking for updates…" : ""
        let updater = Updater()

        DispatchQueue.global(qos: .utility).async {
            do {
                let release = try updater.check()
                DispatchQueue.main.async {
                    self.isCheckingForUpdates = false
                    UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
                    self.updateStatus = ""
                    if let release {
                        self.updateAvailable = release
                        UpdateNotifier.post(
                            title: "Sommelier \(release.version) is available",
                            body: "Open Sommelier to install the update."
                        )
                        if self.autoDownloadUpdates {
                            self.downloadUpdate()
                        }
                    } else if force {
                        self.updateStatus = "Sommelier \(self.appVersion) is up to date."
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.isCheckingForUpdates = false
                    self.updateStatus = ""
                    if force {
                        self.updateError = (error as? SommelierError)?.description ?? error.localizedDescription
                    }
                }
            }
        }
    }

    func downloadUpdate() {
        guard let release = updateAvailable, !isDownloadingUpdate else { return }
        isDownloadingUpdate = true
        updateDownloadProgress = 0
        updateError = nil
        updateStatus = "Downloading Sommelier \(release.version)…"
        let updater = Updater()

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let zip = try updater.download(release) { progress in
                    DispatchQueue.main.async {
                        self.updateDownloadProgress = progress.fraction ?? 0
                    }
                }
                let app = try updater.stage(zip: zip, release: release)
                DispatchQueue.main.async {
                    self.isDownloadingUpdate = false
                    self.updateDownloadProgress = 0
                    self.stagedUpdate = app
                    self.updateStatus = "Update ready — restart to install \(release.version)."
                    UpdateNotifier.post(
                        title: "Sommelier \(release.version) is ready",
                        body: "Restart Sommelier to finish updating."
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self.isDownloadingUpdate = false
                    self.updateDownloadProgress = 0
                    self.updateError = (error as? SommelierError)?.description ?? error.localizedDescription
                }
            }
        }
    }

    func installUpdate() {
        guard let staged = stagedUpdate else { return }
        do {
            try UpdateInstaller.launch(stagedApp: staged, replacing: Bundle.main.bundleURL)
            NSApp.terminate(nil)
        } catch {
            updateError = (error as? SommelierError)?.description ?? error.localizedDescription
        }
    }

    func dismissUpdate() {
        updateAvailable = nil
        stagedUpdate = nil
        updateError = nil
        updateStatus = ""
        UpdateNotifier.clearBadge()
    }

    // MARK: - Derived state

    var selectedBottle: Bottle? {
        guard let id = selectedBottleID else { return nil }
        return gameBottles.first { $0.id == id }
    }

    /// Games managed directly by Sommelier. Store bottles live in the Stores tab.
    var gameBottles: [Bottle] {
        bottles.filter { !$0.isStore }
    }

    var steamBottle: Bottle? {
        bottles.first { $0.store == .steam }
    }

    /// Every title Steam has installed in the store bottle.
    var installedStoreGames: [StoreGame] {
        storeGames.filter { $0.isInstalled }
    }

    var selectedStoreGame: StoreGame? {
        guard let id = selectedStoreGameID else { return nil }
        return storeGames.first { $0.id == id }
    }

    var graphicsRecommendation: GraphicsRecommendation {
        GraphicsRecommendation.current(displaySize: NSScreen.main?.frame.size)
    }

    /// Steam caches a 32×32 client icon for each game at
    /// `Steam/appcache/librarycache/<appid>/<hash>.jpg`.
    func steamIconURL(for game: StoreGame) -> URL? {
        guard let bottle = steamBottle else { return nil }
        let directory = bottle.prefixURL.appendingPathComponent(
            "drive_c/Program Files (x86)/Steam/appcache/librarycache/\(game.appID)",
            isDirectory: true
        )
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey]
        ) else { return nil }
        return files.first {
            $0.pathExtension.lowercased() == "jpg"
                && $0.deletingPathExtension().lastPathComponent.count == 40
        }
    }

    func selectStoreGame(_ game: StoreGame) {
        selectedStoreGameID = game.id
        selectedBottleID = nil
        loadStoreDetails(appID: game.appID)
    }

    func loadStoreDetails(appID: String) {
        guard storeDetails[appID] == nil, !loadingStoreDetails.contains(appID) else { return }
        loadingStoreDetails.insert(appID)
        DispatchQueue.global(qos: .utility).async {
            let details = try? SteamStoreClient.fetch(appID: appID)
            DispatchQueue.main.async {
                self.loadingStoreDetails.remove(appID)
                if let details { self.storeDetails[appID] = details }
            }
        }
    }

    var defaultRuntime: WineRuntime? {
        runtimesManager.defaultRuntime()
    }

    var isBusy: Bool { installingRuntimeID != nil || installingDXVKFor != nil }

    var isRunningSelected: Bool {
        guard let id = selectedBottleID else { return false }
        return runningBottleID == id
    }

    func runtime(for bottle: Bottle) -> WineRuntime? {
        runtimes.first { $0.id == bottle.runtimeID }
    }

    var steamUsesMetalEngine: Bool {
        guard let bottle = steamBottle else { return false }
        return bottle.runtimeID == GraphicsEngineManager.engineID && bottle.renderer == .dxmt
    }

    func requestMicrophoneAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            microphoneStatus = .authorized
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    self.microphoneStatus = granted ? .authorized : .denied
                }
            }
        default:
            microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
            openMicrophoneSettings()
        }
    }

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    var microphoneStatusText: String {
        switch microphoneStatus {
        case .authorized: return "Microphone allowed for voice chat"
        case .denied: return "Microphone denied — open System Settings, enable Sommelier"
        case .restricted: return "Microphone restricted by macOS"
        case .notDetermined: return "Allow Sommelier to use the microphone for in-game voice chat"
        @unknown default: return "Microphone permission unknown"
        }
    }

    func applyDoctorFix(_ fix: DoctorFix) {
        doctorFixMessage = "Running: \(fix.label)…"
        switch fix.kind {
        case .installRuntime:
            installRuntime(RuntimeCatalog.wineDevel1121)
        case .installSteam:
            installSteam()
        case .installMetalEngine:
            installMetalEngine()
        case .repairSteam:
            repairSteam()
        case .installDXVK:
            guard let id = fix.bottleID, let bottle = bottles.first(where: { $0.id == id }) else {
                doctorFixMessage = "Bottle not found."
                return
            }
            installDXVK(for: bottle)
        case .repairPrefix:
            guard let id = fix.bottleID,
                  let bottle = bottles.first(where: { $0.id == id }),
                  let runtime = runtime(for: bottle) else {
                doctorFixMessage = "Bottle or runtime not found."
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try self.runner.ensurePrefix(bottle: bottle, runtime: runtime, log: nil)
                    DispatchQueue.main.async {
                        self.refresh()
                        self.doctorFixMessage = "Prefix repaired."
                    }
                } catch {
                    DispatchQueue.main.async { self.doctorFixMessage = self.describe(error) }
                }
            }
        case .removeRecipes:
            let issues = recipeIssues
            for issue in issues { try? FileManager.default.removeItem(at: issue.url) }
            refresh()
            doctorFixMessage = "Removed \(issues.count) invalid profile file(s)."
        }
    }

    func fixAllDoctorProblems() {
        let fixes = doctorReport?.checks.compactMap(\.fix) ?? []
        guard !fixes.isEmpty else { return }
        let setupKinds: Set<DoctorFix.Kind> = [.installRuntime, .installSteam, .installMetalEngine]
        if fixes.contains(where: { setupKinds.contains($0.kind) }) {
            setUpEverything()
        }
        for fix in fixes where !setupKinds.contains(fix.kind) {
            applyDoctorFix(fix)
        }
    }

    func setUpEverything() {
        guard !isSettingUp else { return }
        isSettingUp = true
        setupProgress = 0
        setupError = nil
        setupMessage = "Checking your Mac…"

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                var runtime = self.runtimesManager.defaultRuntime()
                if runtime == nil {
                    self.updateSetup(0.03, "Installing the Wine runtime…")
                    runtime = try self.runtimesManager.install(RuntimeCatalog.wineDevel1121, progress: { update in
                        let fraction = update.download?.fraction ?? 0
                        self.updateSetup(0.03 + fraction * 0.12, update.message)
                    }, log: { self.updateSetup(nil, $0) })
                }
                guard let runtime else {
                    throw SommelierError.runtimeNotInstalled("Wine runtime")
                }

                self.updateSetup(0.18, "Preparing Steam…")
                var bottle = self.store.list().first { $0.store == .steam }
                let steamExists = bottle.map {
                    FileManager.default.fileExists(atPath: $0.prefixURL.appendingPathComponent("drive_c/Program Files (x86)/Steam/Steam.exe").path)
                } ?? false
                if bottle == nil || !steamExists {
                    bottle = try self.storeManager.install(.steam, runtime: runtime, progress: { update in
                        let fraction = update.fraction ?? 0
                        self.updateSetup(0.18 + fraction * 0.55, update.message)
                    }, log: { self.updateSetup(nil, $0) })
                }

                self.updateSetup(0.78, "Installing the Metal Engine (DXMT)…")
                if !GraphicsEngineManager().isInstalled() {
                    _ = try GraphicsEngineManager().install(progress: { update in
                        let fraction = update.fraction ?? 0
                        self.updateSetup(0.78 + fraction * 0.2, update.message)
                    }, log: { self.updateSetup(nil, $0) })
                }

                if var bottle {
                    bottle.runtimeID = GraphicsEngineManager.engineID
                    bottle.renderer = .dxmt
                    try self.store.save(bottle)
                }

                DispatchQueue.main.async {
                    self.isSettingUp = false
                    self.setupProgress = 1
                    self.setupMessage = "Ready. Sign in to Steam, then install or play a game."
                    self.refresh()
                    self.openSteam()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isSettingUp = false
                    self.setupProgress = 0
                    self.setupError = self.describe(error)
                    self.setupMessage = "Setup stopped."
                }
            }
        }
    }

    private func updateSetup(_ fraction: Double?, _ message: String) {
        DispatchQueue.main.async {
            if let fraction { self.setupProgress = fraction }
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { self.setupMessage = trimmed }
        }
    }

    func playCatalogGame(_ game: CatalogGame) {
        guard let installed = storeGames.first(where: { $0.appID == game.steamAppID }) else {
            openSteamPage(game)
            return
        }
        if game.engine == .metal && !steamUsesMetalEngine {
            if metalEngineInstalled {
                useMetalEngine()
            } else {
                errorMessage = "Run “Set Up Everything” first so R.E.P.O. gets the Metal Engine."
                return
            }
        }
        playStoreGame(installed)
    }

    func openSteamPage(_ game: CatalogGame) {
        openSteamStorePage(appID: game.steamAppID, title: game.title)
    }

    func openSteamStorePage(appID: String, title: String) {
        guard let bottle = steamBottle, let runtime = runtime(for: bottle) else {
            errorMessage = "Run “Set Up Everything” first."
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try self.storeManager.openSteamPage(
                    appID: appID, bottle: bottle, runtime: runtime
                ) { text in
                    DispatchQueue.main.async { self.appendLog(text) }
                }
                DispatchQueue.main.async {
                    self.statusMessage = "Opened \(title) in Steam"
                }
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    func useMetalEngine() {
        guard let runtime = runtimes.first(where: { $0.id == GraphicsEngineManager.engineID }) else {
            errorMessage = "Install the Metal engine first."
            return
        }
        guard var bottle = steamBottle else { return }
        bottle.runtimeID = runtime.id
        bottle.renderer = .dxmt
        do {
            try store.save(bottle)
            refresh()
            metalEngineMessage = "Steam now uses DXMT. Restart Steam to apply it."
            statusMessage = "Metal engine selected for Steam"
        } catch {
            errorMessage = describe(error)
        }
    }

    func installMetalEngine() {
        guard !installingMetalEngine else { return }
        installingMetalEngine = true
        metalEngineProgress = 0
        metalEngineMessage = "Starting Metal engine download…"

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let manager = GraphicsEngineManager()
                let runtime = try manager.install(progress: { update in
                    DispatchQueue.main.async {
                        self.metalEngineProgress = update.fraction
                        self.metalEngineMessage = update.message
                    }
                }, log: { line in
                    DispatchQueue.main.async {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { self.metalEngineMessage = trimmed }
                    }
                })
                DispatchQueue.main.async {
                    var bottle = self.steamBottle
                    if bottle != nil {
                        bottle!.runtimeID = runtime.id
                        bottle!.renderer = .dxmt
                        try? self.store.save(bottle!)
                    }
                    self.installingMetalEngine = false
                    self.metalEngineProgress = nil
                    self.metalEngineInstalled = true
                    self.refresh()
                    self.metalEngineMessage = "Metal engine installed. Restart Steam, then launch the game."
                    self.statusMessage = "Metal engine (DXMT) ready"
                }
            } catch {
                DispatchQueue.main.async {
                    self.installingMetalEngine = false
                    self.metalEngineProgress = nil
                    self.metalEngineMessage = ""
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    func recipe(for bottle: Bottle) -> Recipe? {
        guard let id = bottle.recipeID else { return nil }
        return recipes.first { $0.id == id }
    }

    func isDXVKInstalled(_ bottle: Bottle) -> Bool {
        ComponentInstaller().isInstalled(ComponentCatalog.dxvkMacOS, in: bottle)
    }

    // MARK: - Loading

    func refresh() {
        bottles = store.list()
        runtimes = runtimesManager.installed()
        metalEngineInstalled = GraphicsEngineManager().isInstalled()
        refreshStoreGames()
        microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let loaded = recipeStore.load()
        recipes = loaded.recipes
        recipeIssues = loaded.issues
        doctorReport = Doctor(runtimes: runtimesManager, bottles: store).run()

        let playableBottles = gameBottles
        if let id = selectedBottleID, !playableBottles.contains(where: { $0.id == id }) {
            selectedBottleID = playableBottles.first?.id
        }
        if selectedBottleID == nil {
            selectedBottleID = playableBottles.first?.id
        }
        if let steam = steamBottle {
            storeGames = storeManager.installedGames(in: steam)
        } else {
            storeGames = []
        }
        if runningBottleID == nil, let id = selectedBottleID {
            logText = LogStore.latestText(bottleID: id)
        }
    }

    func selectBottle(_ id: String?) {
        selectedBottleID = id
        if id != nil { selectedStoreGameID = nil }
        guard let id, runningBottleID == nil else { return }
        logText = LogStore.latestText(bottleID: id)
    }

    func scanGames() {
        guard !isScanning else { return }
        isScanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let games = self.scanner.scanAll()
            DispatchQueue.main.async {
                self.scannedGames = games
                self.isScanning = false
            }
        }
    }

    // MARK: - Bottles

    func createBottle(
        name: String,
        executable: URL,
        runtimeID: String,
        recipeID: String?,
        renderer: Renderer,
        source: GameSource = .manual,
        appID: String? = nil
    ) {
        do {
            let game = GameTarget(executablePath: executable.path, source: source, appID: appID)
            let bottle = try store.create(
                name: name.isEmpty ? executable.deletingPathExtension().lastPathComponent : name,
                game: game,
                runtimeID: runtimeID,
                recipeID: recipeID,
                renderer: renderer
            )
            showingAddGame = false
            refresh()
            selectBottle(bottle.id)
            statusMessage = "Created bottle \(bottle.name)"
        } catch {
            errorMessage = describe(error)
        }
    }

    func deleteBottle(_ bottle: Bottle) {
        if runningBottleID == bottle.id {
            stop()
        }
        if let runtime = runtime(for: bottle) {
            runner.shutdown(bottle: bottle, runtime: runtime)
        }
        do {
            try store.delete(id: bottle.id)
            if selectedBottleID == bottle.id { selectedBottleID = nil }
            refresh()
            statusMessage = "Deleted \(bottle.name)"
        } catch {
            errorMessage = describe(error)
        }
    }

    func setRenderer(_ renderer: Renderer, for bottle: Bottle) {
        update(bottle) { $0.renderer = renderer }
    }

    func setRuntime(_ runtimeID: String, for bottle: Bottle) {
        update(bottle) { $0.runtimeID = runtimeID }
    }

    func setRecipe(_ recipeID: String?, for bottle: Bottle) {
        update(bottle) { $0.recipeID = recipeID }
    }

    func setArguments(_ text: String, for bottle: Bottle) {
        let args = text.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        update(bottle) { $0.game.arguments = args }
    }

    func setEnvironment(_ text: String, for bottle: Bottle) {
        update(bottle) { $0.environment = Self.parseKeyValues(text) }
    }

    func setDLLOverrides(_ text: String, for bottle: Bottle) {
        update(bottle) { $0.dllOverrides = Self.parseKeyValues(text) }
    }

    func setCompatibility(_ status: CompatStatus, for bottle: Bottle) {
        update(bottle) { $0.compat = status }
    }

    private func update(_ bottle: Bottle, _ mutate: (inout Bottle) -> Void) {
        do {
            try store.update(id: bottle.id) { mutate(&$0) }
            refresh()
        } catch {
            errorMessage = describe(error)
        }
    }

    // MARK: - Playing

    func play(_ bottle: Bottle) {
        guard runningBottleID == nil else { return }
        runningBottleID = bottle.id
        selectedBottleID = bottle.id
        logText = ""
        lastExitStatus = nil

        let recipe = recipe(for: bottle)

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let game = try self.runner.launch(bottle: bottle, recipe: recipe, options: .init()) { text in
                    DispatchQueue.main.async { self.appendLog(text) }
                }
                DispatchQueue.main.async {
                    self.runningProcess = game.process
                    self.statusMessage = "Running \(bottle.name)"
                    game.process.onExit { status in
                        DispatchQueue.main.async {
                            self.runningProcess = nil
                            self.runningBottleID = nil
                            self.lastExitStatus = status
                            self.refresh()
                            if let id = self.selectedBottleID {
                                self.logText = LogStore.latestText(bottleID: id)
                            }
                            if status != 0 {
                                self.statusMessage = "\(bottle.name) exited with status \(status)"
                            }
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.runningBottleID = nil
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    /// Synchronous shutdown used by `applicationWillTerminate`. Do not dispatch
    /// this: the process exits immediately after it returns.
    func shutdownForQuit() {
        var ids = Set<String>()
        if let id = runningBottleID { ids.insert(id) }
        if let steam = steamBottle { ids.insert(steam.id) }

        for id in ids {
            guard let bottle = bottles.first(where: { $0.id == id }),
                  let runtime = runtime(for: bottle) else { continue }
            runner.shutdown(bottle: bottle, runtime: runtime, timeout: 3)

            // The patched engine's wineserver can abort on -k. Signal the
            // processes whose command line contains this bottle's prefix as a
            // fallback, so Steam cannot survive with a Dock icon.
            var patterns = [bottle.prefixURL.path]
            if bottle.store == .steam {
                patterns.append("Steam.exe")
                patterns.append("steamwebhelper_real.exe")
                patterns.append("steamwebhelper.exe")
            }
            for pattern in patterns {
                _ = try? ProcessRunner.run(
                    URL(fileURLWithPath: "/usr/bin/pkill"),
                    arguments: ["-TERM", "-f", pattern],
                    environment: ProcessInfo.processInfo.environment,
                    timeout: 4
                )
            }
        }

        runningProcess?.terminate()
        storeProcess?.terminate()
        runningProcess = nil
        storeProcess = nil
        runningBottleID = nil
    }

    func stop() {
        runningProcess?.terminate()
        storeProcess?.terminate()
        if let id = runningBottleID,
           let bottle = bottles.first(where: { $0.id == id }),
           let runtime = runtime(for: bottle) {
            DispatchQueue.global(qos: .userInitiated).async {
                self.runner.shutdown(bottle: bottle, runtime: runtime)
            }
        }
        runningProcess = nil
        storeProcess = nil
        runningBottleID = nil
        statusMessage = "Stopped"
    }

    private func appendLog(_ text: String) {
        logText += text
        if logText.count > 400_000 {
            logText = String(logText.suffix(300_000))
        }
    }

    // MARK: - Stores

    func installSteam() {
        guard installingStore == nil else { return }
        guard let runtime = defaultRuntime else {
            errorMessage = "Install a Wine runtime first, in the Runtimes tab."
            return
        }
        installingStore = .steam
        storeInstallFraction = 0
        storeInstallMessage = "Preparing Steam…"

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try self.storeManager.install(.steam, runtime: runtime, progress: { update in
                    DispatchQueue.main.async {
                        self.storeInstallMessage = update.message
                        self.storeInstallFraction = update.fraction
                    }
                }, log: { line in
                    DispatchQueue.main.async {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { self.storeInstallMessage = trimmed }
                    }
                })
                DispatchQueue.main.async {
                    self.installingStore = nil
                    self.storeInstallFraction = nil
                    self.storeInstallMessage = ""
                    self.refresh()
                    self.section = .stores
                    self.statusMessage = "Steam is ready — open it and sign in"
                }
            } catch {
                DispatchQueue.main.async {
                    self.installingStore = nil
                    var message = self.describe(error)
                    if let log = self.storeManager.lastInstallLogURL {
                        message += "\nLog: \(log.path)"
                    }
                    self.errorMessage = message
                }
            }
        }
    }

    func openSteam() {
        launchSteam(restart: false)
    }

    func restartSteam() {
        launchSteam(restart: true)
    }

    private func launchSteam(restart: Bool) {
        guard let bottle = steamBottle else {
            errorMessage = "Steam is not installed yet."
            return
        }
        guard let runtime = runtime(for: bottle) else {
            errorMessage = "The runtime for the Steam bottle is missing."
            return
        }
        logText = ""
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let running = try restart
                    ? self.storeManager.restartUI(bottle: bottle, runtime: runtime) { text in
                        DispatchQueue.main.async { self.appendLog(text) }
                    }
                    : self.storeManager.launchUI(bottle: bottle, runtime: runtime) { text in
                        DispatchQueue.main.async { self.appendLog(text) }
                    }
                DispatchQueue.main.async {
                    self.storeProcess = running.process
                    self.runningBottleID = bottle.id
                    self.statusMessage = "Steam is running"
                    running.process.onExit { _ in
                        DispatchQueue.main.async {
                            self.storeProcess = nil
                            self.runningBottleID = nil
                            self.refreshStoreGames()
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    func repairSteam() {
        guard let bottle = steamBottle, let runtime = runtime(for: bottle) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.storeManager.prepareSteam(bottle: bottle, runtime: runtime)
                DispatchQueue.main.async {
                    self.statusMessage = "Steam UI shim re-applied"
                }
            } catch {
                DispatchQueue.main.async { self.errorMessage = self.describe(error) }
            }
        }
    }

    func refreshStoreGames() {
        guard let bottle = steamBottle else {
            storeGames = []
            return
        }
        storeGames = storeManager.installedGames(in: bottle)
        if selectedStoreGameID == nil || !storeGames.contains(where: { $0.id == selectedStoreGameID }) {
            selectedStoreGameID = installedStoreGames.first?.id
            if let id = selectedStoreGameID {
                if let game = storeGames.first(where: { $0.id == id }) {
                    loadStoreDetails(appID: game.appID)
                }
            }
        }
    }

    func playStoreGame(_ game: StoreGame) {
        guard let bottle = steamBottle, let runtime = runtime(for: bottle) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let running = try self.storeManager.play(game, in: bottle, runtime: runtime) { text in
                    DispatchQueue.main.async { self.appendLog(text) }
                }
                DispatchQueue.main.async {
                    self.storeProcess = running.process
                    self.runningBottleID = bottle.id
                    self.statusMessage = "Launching \(game.name) through Steam"
                    running.process.onExit { _ in
                        DispatchQueue.main.async {
                            self.storeProcess = nil
                            self.runningBottleID = nil
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async { self.errorMessage = self.describe(error) }
            }
        }
    }

    // MARK: - Components

    func installDXVK(for bottle: Bottle) {
        guard installingDXVKFor == nil, let runtime = runtime(for: bottle) else {
            if runtime(for: bottle) == nil {
                errorMessage = "This bottle references a runtime that is not installed."
            }
            return
        }
        installingDXVKFor = bottle.id
        installProgress = 0
        installMessage = "Installing DXVK…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try self.runner.installDXVK(bottle: bottle, runtime: runtime, progress: { fraction, message in
                    DispatchQueue.main.async {
                        self.installProgress = fraction
                        self.installMessage = message
                    }
                }, log: { line in
                    DispatchQueue.main.async { self.installMessage = line }
                })
                DispatchQueue.main.async {
                    self.installingDXVKFor = nil
                    self.installProgress = 0
                    self.installMessage = ""
                    self.statusMessage = "DXVK installed"
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self.installingDXVKFor = nil
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    // MARK: - Runtimes

    func installRuntime(_ catalog: CatalogRuntime) {
        guard installingRuntimeID == nil else { return }
        installingRuntimeID = catalog.id
        installProgress = 0
        installMessage = "Preparing \(catalog.displayName)…"

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let runtime = try self.runtimesManager.install(catalog, progress: { update in
                    DispatchQueue.main.async {
                        self.installMessage = update.message
                        if let fraction = update.download?.fraction {
                            self.installProgress = fraction
                        }
                    }
                }, log: { line in
                    DispatchQueue.main.async { self.installMessage = line }
                })
                DispatchQueue.main.async {
                    self.installingRuntimeID = nil
                    self.installProgress = 0
                    self.installMessage = ""
                    self.statusMessage = "Installed \(runtime.displayName)"
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self.installingRuntimeID = nil
                    self.installProgress = 0
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    func installLatestRuntime() {
        guard installingRuntimeID == nil else { return }
        installingRuntimeID = "latest"
        installMessage = "Looking up the latest Wine build…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let catalog = try RuntimeCatalog.fetchLatestWine()
                DispatchQueue.main.async {
                    self.installingRuntimeID = nil
                    self.installRuntime(catalog)
                }
            } catch {
                DispatchQueue.main.async {
                    self.installingRuntimeID = nil
                    self.errorMessage = self.describe(error)
                }
            }
        }
    }

    func addLocalRuntime(url: URL) {
        do {
            let name = url.deletingPathExtension().lastPathComponent
            let runtime = try runtimesManager.addLocal(name: name, path: url)
            refresh()
            statusMessage = "Registered \(runtime.displayName)"
        } catch {
            errorMessage = describe(error)
        }
    }

    func removeRuntime(_ runtime: WineRuntime) {
        if bottles.contains(where: { $0.runtimeID == runtime.id }) {
            errorMessage = "Delete the bottles that use this runtime first."
            return
        }
        do {
            try runtimesManager.remove(id: runtime.id)
            refresh()
            statusMessage = "Removed \(runtime.displayName)"
        } catch {
            errorMessage = describe(error)
        }
    }

    // MARK: - Files

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openLogFolder(for bottle: Bottle) {
        let directory = AppPaths.logDirectory(bottleID: bottle.id)
        if FileManager.default.fileExists(atPath: directory.path) {
            NSWorkspace.shared.open(directory)
        }
    }

    func copyDoctorReport() {
        guard let report = doctorReport else { return }
        let text = report.checks.map { check in
            let status: String
            switch check.status {
            case .ok: status = "OK"
            case .warning: status = "WARN"
            case .failure: status = "FAIL"
            case .info: status = "INFO"
            }
            return "[\(status)] \(check.name): \(check.detail)"
        }.joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        statusMessage = "Doctor report copied"
    }

    // MARK: - Helpers

    static func parseKeyValues(_ text: String) -> [String: String] {
        EnvironmentText.parse(text)
    }

    static func formatKeyValues(_ values: [String: String]) -> String {
        EnvironmentText.format(values)
    }

    private func describe(_ error: Error) -> String {
        (error as? SommelierError)?.description ?? error.localizedDescription
    }
}
