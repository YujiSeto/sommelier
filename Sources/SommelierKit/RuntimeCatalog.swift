import Foundation

/// A downloadable, curated runtime build.
///
/// Sommelier never bundles Wine. It downloads immutable archives from their
/// upstream release pages and verifies the SHA-256 before unpacking, so the repo
/// stays small and the licensing stays clean (Wine is LGPL-2.1+).
public struct CatalogRuntime: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let version: String
    public let kind: RuntimeKind
    public let arch: RuntimeArch
    public let url: URL
    public let sha256: String
    public let sizeBytes: Int
    public let summary: String
    public let license: String

    public var sizeMB: Int { Int((Double(sizeBytes) / 1_000_000).rounded()) }
}

public enum RuntimeCatalog {
    /// Wine 11.21 (development branch), built for macOS by Gcenx.
    ///
    /// Includes wine-mono 11.3.0, wine-gecko 2.47.4, GStreamer 1.28.1,
    /// MoltenVK and the Vulkan loader, which makes DXVK possible.
    public static let wineDevel1121 = CatalogRuntime(
        id: "gcenx-wine-devel-11.21",
        displayName: "Wine 11.21 (devel)",
        version: "11.21",
        kind: .wine,
        arch: .x86_64,
        url: URL(string: "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.21/wine-devel-11.21-osx64.tar.xz")!,
        sha256: "9909b486657e10ab66c7279371ae1f990345b596b3b1b3a0cf21f28af24fa0ce",
        sizeBytes: 225_612_636,
        summary: "Free, open-source Wine build with MoltenVK. Needs Rosetta 2 on Apple Silicon.",
        license: "LGPL-2.1-or-later"
    )

    public static let all: [CatalogRuntime] = [wineDevel1121]

    public static func find(_ id: String) -> CatalogRuntime? {
        all.first { $0.id == id || $0.version == id || $0.id.hasSuffix(id) }
    }
}

/// A downloadable component that is installed into a bottle rather than system-wide.
public struct CatalogComponent: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let version: String
    public let url: URL
    public let sha256: String
    public let sizeBytes: Int
    public let summary: String
}

public enum ComponentCatalog {
    /// DXVK for macOS, repacked by Gcenx. DX10/11 → Vulkan → MoltenVK → Metal.
    ///
    /// 1.10.3 is the last DXVK branch that works reliably through MoltenVK;
    /// newer DXVK releases target Vulkan features Metal does not expose.
    public static let dxvkMacOS = CatalogComponent(
        id: "dxvk-macos-async",
        displayName: "DXVK 1.10.3 (async)",
        version: "1.10.3",
        url: URL(string: "https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack-builtin.tar.gz")!,
        sha256: "810b1e5caf8ce975b784fae866a130ad23fa0ea233b0e5609cbc4a45f3ef6f00",
        sizeBytes: 2_800_000,
        summary: "Direct3D 10/11 over Vulkan. Much faster than WineD3D for most games; the macOS repack does not include D3D9."
    )

    public static let all: [CatalogComponent] = [dxvkMacOS]

    public static func find(_ id: String) -> CatalogComponent? {
        all.first { $0.id == id || $0.version == id }
    }
}
