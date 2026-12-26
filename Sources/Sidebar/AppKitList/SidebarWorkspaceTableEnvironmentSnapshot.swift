import CmuxAppKitSupportUI
import CmuxFoundation
import SwiftUI

/// Value-only SwiftUI environment forwarded into each independently hosted table cell.
struct SidebarWorkspaceTableEnvironmentSnapshot {
    let colorScheme: ColorScheme
    let globalFontMagnificationPercent: Int
#if DEBUG
    let lazyContractProbe: SidebarLazyContractProbe
#endif
    /// macOS Display accessibility settings the AppKit rows paint with.
    var displayAccessibility: DisplayAccessibilityOptions = .standard
    /// Hex of the opaque terminal-matched backdrop, or `nil` over material.
    var readabilityBackdropHex: String? = nil

    func hasEquivalentPresentation(to other: Self) -> Bool {
        colorScheme == other.colorScheme
            && globalFontMagnificationPercent == other.globalFontMagnificationPercent
            && displayAccessibility == other.displayAccessibility
            && readabilityBackdropHex == other.readabilityBackdropHex
    }
}
