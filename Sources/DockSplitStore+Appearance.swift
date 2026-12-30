import Bonsplit
import CmuxAppKitSupportUI
import CmuxSettings
import CmuxTerminal
import CoreGraphics

extension DockSplitStore {
    /// Applies Dock chrome using the window's already-resolved theme color.
    /// Bonsplit is an AppKit-hosted subtree, so it cannot safely infer the
    /// active cmux scheme from the ambient window appearance.
    func applyGhosttyChrome(
        from config: GhosttyConfig,
        windowAppearance: WindowAppearanceSnapshot
    ) {
        bonsplitController.configuration.appearance = Self.makeAppearance(
            from: config,
            windowAppearance: windowAppearance
        )
    }

    static func makeConfiguration() -> BonsplitConfiguration {
        let config = GhosttyConfig.loadForCmux()
        return BonsplitConfiguration(
            allowCloseTabs: !CloseTabWarningStore(defaults: .standard).hidesTabCloseButton,
            allowTabReordering: true,
            allowCrossPaneTabMove: true,
            autoCloseEmptyPanes: true,
            contentViewLifecycle: .keepAllAlive,
            newTabPosition: .current,
            tabBarVisibility: resolvedTabBarVisibility(),
            appearance: makeAppearance(from: config)
        )
    }

    /// Resolves the app-level `app.tabBarVisibility` setting to bonsplit's
    /// visibility mode.
    static func resolvedTabBarVisibility() -> TabBarVisibility {
        AppCatalogSection().tabBarVisibility.value(in: .standard).bonsplitVisibility
    }

    /// Re-resolves `app.tabBarVisibility` into this Dock's split controller so
    /// an open Dock picks up a settings change without a relaunch.
    func refreshTabBarVisibility() {
        let visibility = Self.resolvedTabBarVisibility()
        var configuration = bonsplitController.configuration
        guard configuration.tabBarVisibility != visibility else { return }
        configuration.tabBarVisibility = visibility
        bonsplitController.configuration = configuration
    }

    static func makeAppearance(from config: GhosttyConfig) -> BonsplitConfiguration.Appearance {
        makeAppearance(from: config, windowAppearance: nil)
    }

    /// Resolves Dock Bonsplit chrome against the mounted window backdrop when available.
    static func makeAppearance(
        from config: GhosttyConfig,
        windowAppearance: WindowAppearanceSnapshot?
    ) -> BonsplitConfiguration.Appearance {
        let sharesWindowBackdrop = Workspace.usesWindowRootTerminalBackdrop()
        let renderingMode = windowAppearance?.terminalRenderingMode
            ?? WindowAppearanceSnapshot.terminalRenderingMode(
                usesHostLayerBackground: GhosttyApp.shared.usesHostLayerBackground
            )
        // The controller is created before SwiftUI mounts the Dock view, so
        // there may not be a ``WindowAppearanceSnapshot`` yet. Resolve that
        // first configuration through the same terminal-theme authority as
        // the mounted path instead of letting Bonsplit fall back to the
        // host window's ambient appearance for one render pass.
        let chromeBackgroundColor = windowAppearance?.resolvedChromeBackgroundColor
            ?? Workspace.resolvedTerminalChromeBackgroundColor(
                backgroundColor: config.backgroundColor,
                backgroundOpacity: config.backgroundOpacity
            )
        return BonsplitConfiguration.Appearance(
            tabBarHeight: WindowChromeMetrics.bonsplitTabBarHeight,
            tabTitleFontSize: config.surfaceTabBarFontSize,
            splitButtonBackdropEffect: Workspace.bonsplitSplitButtonBackdropEffect(),
            splitButtonTooltips: Workspace.currentSplitButtonTooltips(),
            chromeColors: Workspace.bonsplitChromeColors(
                backgroundColor: config.backgroundColor,
                backgroundOpacity: config.backgroundOpacity,
                sharesWindowBackdrop: sharesWindowBackdrop,
                renderingMode: renderingMode,
                paneBorderColorHex: PaneChromeSettings.paneBorderColorHex(),
                splitDividerColor: config.splitDividerColor,
                chromeBackgroundColor: chromeBackgroundColor,
                chromeHost: windowAppearance == nil ? .workspace : .dock,
                increaseContrast: DisplayAccessibilityOptions.current.increaseContrast
            ),
            usesSharedBackdrop: sharesWindowBackdrop
        )
    }
}
