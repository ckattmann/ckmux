import AppKit
import CmuxCommandPalette

extension ContentView {
    static func commandPaletteSurfaceNavigationContributions()
        -> [CommandPaletteCommandContribution] {
        func constant(_ value: String) -> (CommandPaletteContextSnapshot) -> String {
            { _ in value }
        }

        let subtitle = constant(
            String(
                localized: "command.surfaceNavigation.subtitle",
                defaultValue: "Surface Navigation"
            )
        )
        let contributions = [
            CommandPaletteCommandContribution(
                commandId: "palette.nextTabInPane",
                title: constant(
                    String(
                        localized: "command.nextTabInPane.title",
                        defaultValue: "Next Tab in Pane"
                    )
                ),
                subtitle: subtitle,
                keywords: ["next", "tab", "pane"],
                when: { $0.bool(CommandPaletteContextKeys.hasFocusedPanel) }
            ),
            CommandPaletteCommandContribution(
                commandId: "palette.previousTabInPane",
                title: constant(
                    String(
                        localized: "command.previousTabInPane.title",
                        defaultValue: "Previous Tab in Pane"
                    )
                ),
                subtitle: subtitle,
                keywords: ["previous", "tab", "pane"],
                when: { $0.bool(CommandPaletteContextKeys.hasFocusedPanel) }
            ),
        ]
        return contributions
    }

    func registerSurfaceNavigationCommandHandlers(
        _ registry: inout CommandPaletteHandlerRegistry,
        dock: DockSplitStore? = nil
    ) {
        registry.register(commandId: "palette.nextTabInPane") {
            if let dock {
                _ = dock.performShortcutCommand(.selectNextSurface)
                return
            }
            tabManager.selectNextSurface()
        }
        registry.register(commandId: "palette.previousTabInPane") {
            if let dock {
                _ = dock.performShortcutCommand(.selectPreviousSurface)
                return
            }
            tabManager.selectPreviousSurface()
        }
    }
}
