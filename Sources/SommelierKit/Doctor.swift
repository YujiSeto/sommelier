import Foundation
import Metal

/// A concrete repair that the UI can run for a Doctor check.
public struct DoctorFix: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case installRuntime
        case installSteam
        case installMetalEngine
        case repairSteam
        case installDXVK
        case repairPrefix
        case removeRecipes
    }

    public var kind: Kind
    public var bottleID: String?
    public var label: String

    public init(kind: Kind, bottleID: String? = nil, label: String) {
        self.kind = kind
        self.bottleID = bottleID
        self.label = label
    }
}

public struct DoctorCheck: Identifiable, Hashable, Codable, Sendable {
    public enum Status: String, Codable, Sendable {
        case ok
        case warning
        case failure
        case info

        public var symbol: String {
            switch self {
            case .ok: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .failure: return "xmark.octagon.fill"
            case .info: return "info.circle"
            }
        }
    }

    public var id: String { name }
    public var name: String
    public var status: Status
    public var detail: String
    public var suggestion: String?
    public var fix: DoctorFix?

    public init(name: String, status: Status, detail: String, suggestion: String? = nil, fix: DoctorFix? = nil) {
        self.name = name
        self.status = status
        self.detail = detail
        self.suggestion = suggestion
        self.fix = fix
    }
}

public struct DoctorReport: Codable, Sendable {
    public var checks: [DoctorCheck]

    public var isHealthy: Bool {
        !checks.contains { $0.status == .failure }
    }

    public var runtimeInstalled: Bool {
        checks.contains { $0.name == "Wine runtime" && ($0.status == .ok || $0.status == .info) }
    }
}

/// Environment checks that answer "why doesn't this run yet?".
public final class Doctor {
    private let runtimes: RuntimeManager
    private let bottles: BottleStore

    public init(runtimes: RuntimeManager = RuntimeManager(), bottles: BottleStore = BottleStore()) {
        self.runtimes = runtimes
        self.bottles = bottles
    }

    public func run() -> DoctorReport {
        var checks: [DoctorCheck] = []

        let version = HostInfo.macOSVersion
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        checks.append(DoctorCheck(
            name: "macOS",
            status: major >= 14 ? .ok : .failure,
            detail: "macOS \(version)",
            suggestion: major >= 14 ? nil : "Sommelier needs macOS 14 (Sonoma) or newer."
        ))

        let arch = HostInfo.architecture
        checks.append(DoctorCheck(
            name: "Processor",
            status: arch == "arm64" ? .ok : .warning,
            detail: "\(HostInfo.chipName) (\(arch))",
            suggestion: arch == "arm64" ? nil : "Apple Silicon is recommended; Intel Macs are not a supported target."
        ))

        if arch == "arm64" {
            let rosetta = HostInfo.rosettaAvailable
            checks.append(DoctorCheck(
                name: "Rosetta 2",
                status: rosetta ? .ok : .failure,
                detail: rosetta ? "Available — x86_64 Wine can run" : "Not installed",
                suggestion: rosetta ? nil : "Run: softwareupdate --install-rosetta --agree-to-license"
            ))
        }

        let memory = HostInfo.memoryGB
        checks.append(DoctorCheck(
            name: "Memory",
            status: memory >= 16 ? .ok : .warning,
            detail: "\(memory) GB unified memory",
            suggestion: memory >= 16 ? nil : "8 GB Macs can play small 2D indies, but expect swapping."
        ))

        let disk = HostInfo.freeDiskGB()
        checks.append(DoctorCheck(
            name: "Disk space",
            status: disk >= 20 ? .ok : (disk >= 8 ? .warning : .failure),
            detail: String(format: "%.0f GB free", disk),
            suggestion: disk >= 20 ? nil : "Each bottle plus a game can take several GB."
        ))

        if let device = MTLCreateSystemDefaultDevice() {
            checks.append(DoctorCheck(
                name: "Metal GPU",
                status: .ok,
                detail: device.name
            ))
        } else {
            checks.append(DoctorCheck(
                name: "Metal GPU",
                status: .warning,
                detail: "No Metal device reported",
                suggestion: "Games will not render if Metal is unavailable (for example over some remote sessions)."
            ))
        }

        let installed = runtimes.installed()
        if installed.isEmpty {
            checks.append(DoctorCheck(
                name: "Wine runtime",
                status: .failure,
                detail: "None installed",
                suggestion: "One click installs Wine 11.21 (~226 MB).",
                fix: DoctorFix(kind: .installRuntime, label: "Install Wine")
            ))
        } else {
            let names = installed.map { "\($0.displayName) [\($0.id)]" }.joined(separator: ", ")
            checks.append(DoctorCheck(name: "Wine runtime", status: .ok, detail: names))
        }

        let bottleCount = bottles.list().count
        checks.append(DoctorCheck(
            name: "Bottles",
            status: .info,
            detail: bottleCount == 0 ? "No bottles yet" : "\(bottleCount) bottle\(bottleCount == 1 ? "" : "s")"
        ))

        let storeBottle = bottles.list().first { $0.store == .steam }
        if let storeBottle {
            let steamExe = storeBottle.prefixURL
                .appendingPathComponent("drive_c/Program Files (x86)/Steam/Steam.exe")
            if FileManager.default.fileExists(atPath: steamExe.path) {
                checks.append(DoctorCheck(
                    name: "Steam",
                    status: .ok,
                    detail: "Installed in bottle [\(storeBottle.id)]"
                ))
            } else {
                checks.append(DoctorCheck(
                    name: "Steam",
                    status: .failure,
                    detail: "The Steam bottle exists but Steam.exe is missing",
                    suggestion: "Repair reinstalls the Windows Steam client into the existing bottle.",
                    fix: DoctorFix(kind: .repairSteam, label: "Repair Steam")
                ))
            }
        } else {
            checks.append(DoctorCheck(
                name: "Steam",
                status: .warning,
                detail: "Not installed",
                suggestion: "One click installs the Windows Steam client; you sign in afterwards.",
                fix: DoctorFix(kind: .installSteam, label: "Install Steam")
            ))
        }

        if GraphicsEngineManager().isInstalled() {
            checks.append(DoctorCheck(
                name: "Metal Engine (DXMT)",
                status: .ok,
                detail: "Installed — used by Unity 6 / Direct3D 11.1 games"
            ))
        } else {
            checks.append(DoctorCheck(
                name: "Metal Engine (DXMT)",
                status: .warning,
                detail: "Not installed",
                suggestion: "Needed by R.E.P.O. and other Unity 6 games. One click (~280 MB).",
                fix: DoctorFix(kind: .installMetalEngine, label: "Install Metal Engine")
            ))
        }

        for bottle in bottles.list() {
            if !FileManager.default.fileExists(atPath: bottle.prefixURL.path) {
                checks.append(DoctorCheck(
                    name: "Bottle [\(bottle.id)]",
                    status: .failure,
                    detail: "The Wine prefix is missing",
                    suggestion: "Create a fresh prefix for this bottle.",
                    fix: DoctorFix(kind: .repairPrefix, bottleID: bottle.id, label: "Repair prefix")
                ))
            } else if bottle.renderer == .dxvk, !ComponentInstaller().isInstalled(ComponentCatalog.dxvkMacOS, in: bottle) {
                checks.append(DoctorCheck(
                    name: "DXVK [\(bottle.id)]",
                    status: .warning,
                    detail: "Renderer is DXVK but DXVK is not installed",
                    suggestion: "Install the DXVK component into this bottle.",
                    fix: DoctorFix(kind: .installDXVK, bottleID: bottle.id, label: "Install DXVK")
                ))
            }
        }

        let recipeIssues = RecipeStore().load().issues
        if !recipeIssues.isEmpty {
            checks.append(DoctorCheck(
                name: "Game profiles",
                status: .warning,
                detail: "\(recipeIssues.count) invalid profile file(s) ignored",
                suggestion: "Remove the invalid files. Compatibility is applied automatically otherwise.",
                fix: DoctorFix(kind: .removeRecipes, label: "Remove invalid files")
            ))
        }

        let missing = WinetricksManager.missingOptionalTools()
        if missing.isEmpty {
            checks.append(DoctorCheck(name: "Winetricks helpers", status: .ok, detail: "cabextract found"))
        } else {
            checks.append(DoctorCheck(
                name: "Winetricks helpers",
                status: .warning,
                detail: "Missing \(missing.joined(separator: ", "))",
                suggestion: "Run: brew install \(missing.joined(separator: " ")) — needed by some Visual C++/.NET installers."
            ))
        }

        if let gptk = Self.detectGPTK() {
            checks.append(DoctorCheck(name: "Game Porting Toolkit", status: .info, detail: "Found at \(gptk)"))
        }
        if let crossover = Self.detectCrossOver() {
            checks.append(DoctorCheck(name: "CrossOver", status: .info, detail: "Found at \(crossover)"))
        }

        if major >= 27, arch == "arm64" {
            checks.append(DoctorCheck(
                name: "Rosetta sunset",
                status: .warning,
                detail: "Apple is phasing Rosetta 2 out after macOS 27",
                suggestion: "x86_64 Wine still works for now. Future Sommelier versions will need an arm64 Wine + FEX runtime for new macOS releases."
            ))
        }

        if !installed.isEmpty {
            checks.append(DoctorCheck(
                name: "Recommended renderer",
                status: .info,
                detail: "DXVK for Direct3D 10/11 indie games; WineD3D as the compatibility fallback."
            ))
        }

        return DoctorReport(checks: checks)
    }

    static func detectGPTK() -> String? {
        let candidates = [
            "/opt/homebrew/opt/game-porting-toolkit",
            "/usr/local/opt/game-porting-toolkit",
            "/Applications/Game Porting Toolkit.app",
            NSHomeDirectory() + "/Applications/Game Porting Toolkit.app",
        ]
        for candidate in candidates where FileManager.default.fileExists(atPath: candidate) {
            return candidate
        }
        return nil
    }

    static func detectCrossOver() -> String? {
        let candidates = [
            "/Applications/CrossOver.app",
            NSHomeDirectory() + "/Applications/CrossOver.app",
        ]
        for candidate in candidates where FileManager.default.fileExists(atPath: candidate) {
            return candidate
        }
        return nil
    }
}
