import CryptoKit
import Foundation

public enum Hashing {
    /// Streaming SHA-256 so a 250 MB runtime archive never has to fit in memory.
    public static func sha256(ofFileAt url: URL) throws -> String {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw SommelierError.io("Cannot read \(url.path): \(error.localizedDescription)")
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Facts about the host Mac, reported by `sommelier doctor`.
public enum HostInfo {
    public static var macOSVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    public static var architecture: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    public static var chipName: String {
        sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
    }

    public static var memoryGB: Int {
        let bytes = sysctlInt64("hw.memsize") ?? 0
        return Int(bytes / 1_073_741_824)
    }

    /// Rosetta 2 is required to run x86_64 Wine on Apple Silicon.
    public static var rosettaAvailable: Bool {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/arch") else { return false }
        let result = try? ProcessRunner.run(
            URL(fileURLWithPath: "/usr/bin/arch"),
            arguments: ["-x86_64", "/usr/bin/true"],
            timeout: 10
        )
        return result?.exitCode == 0
    }

    public static func freeDiskGB(at url: URL = AppPaths.home) -> Double {
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let bytes = values.volumeAvailableCapacityForImportantUsage else { return 0 }
        return Double(bytes) / 1_073_741_824
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    static func sysctlInt64(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
}
