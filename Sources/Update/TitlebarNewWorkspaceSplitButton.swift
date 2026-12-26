import SwiftUI
import AppKit
import CmuxSettings

/// Geometry shared by the visible split button and the hidden minimal-mode
/// click lanes (`TitlebarControlsHitRegions`), so both stay in lockstep.
enum TitlebarNewWorkspaceSplitButtonMetrics {
    static func dropdownIconSize(config: TitlebarControlsStyleConfig) -> CGFloat { max(6, config.iconSize - 6) }
}
