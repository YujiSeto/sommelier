import CoreGraphics
import Foundation

/// A conservative starting point for a Mac. Sommelier chooses the renderer;
/// resolution and quality are set in the game's own graphics menu.
public struct GraphicsRecommendation: Hashable, Sendable {
    public var chip: String
    public var memoryGB: Int
    public var resolution: String
    public var quality: String
    public var summary: String

    public static func current(displaySize: CGSize?) -> GraphicsRecommendation {
        let chip = HostInfo.chipName
        let memory = HostInfo.memoryGB
        let resolution: String
        if let displaySize, displaySize.width > 0, displaySize.height > 0 {
            resolution = "\(Int(displaySize.width))×\(Int(displaySize.height))"
        } else {
            resolution = "Native"
        }

        let quality: String
        if memory >= 24 || chip.localizedCaseInsensitiveContains("Pro") || chip.localizedCaseInsensitiveContains("Max") || chip.localizedCaseInsensitiveContains("Ultra") {
            quality = "High"
        } else if memory >= 16 {
            quality = "Medium"
        } else {
            quality = "Low–Medium"
        }

        return GraphicsRecommendation(
            chip: chip,
            memoryGB: memory,
            resolution: resolution,
            quality: quality,
            summary: "DXMT · \(resolution) · \(quality) · Fullscreen. Sommelier picks the engine; set resolution and quality in the game's graphics menu and lower one step if a busy scene stutters."
        )
    }
}
