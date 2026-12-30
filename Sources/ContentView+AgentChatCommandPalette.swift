import AppKit
import CmuxCommandPalette
import CmuxTerminal
import Foundation

extension ContentView {
    /// Maps built-in palette commands back to their configurable action identifiers.
    func commandPaletteConfigActionID(for commandId: String) -> String? {
        switch commandId {
        case "palette.newTerminalTab":
            return CmuxSurfaceTabBarBuiltInAction.newTerminal.configID
        case "palette.newAgentChat":
            return CmuxSurfaceTabBarBuiltInAction.newAgentChat.configID
        case Self.commandPaletteCopyActionCommandID(.copyWorkingDirectory):
            return CmuxSurfaceTabBarBuiltInAction.copyWorkingDirectory.configID
        case Self.commandPaletteCopyActionCommandID(.copyProjectRoot):
            return CmuxSurfaceTabBarBuiltInAction.copyProjectRoot.configID
        case Self.commandPaletteCopyActionCommandID(.copyScreen):
            return CmuxSurfaceTabBarBuiltInAction.copyScreen.configID
        default:
            return nil
        }
    }

    /// Palette command id for a built-in copy action, e.g.
    /// `palette.copyWorkingDirectory` for `cmux.copyWorkingDirectory`.
    static func commandPaletteCopyActionCommandID(_ action: CmuxSurfaceTabBarBuiltInAction) -> String {
        "palette." + action.configID.replacingOccurrences(of: "cmux.", with: "")
    }

    /// Returns the built-in Agent Chat palette contribution when its rollout is enabled.
    static func commandPaletteNewAgentChatContributions() -> [CommandPaletteCommandContribution] {
        guard CmuxFeatureFlags.shared.isAgentChatUIEnabled else { return [] }
        return [CommandPaletteCommandContribution(
            commandId: "palette.newAgentChat",
            title: { _ in String(localized: "command.newAgentChat.title", defaultValue: "New agent chat") },
            subtitle: { _ in String(localized: "command.newAgentChat.subtitle", defaultValue: "Agent Chat") },
            keywords: ["create", "new", "agent", "chat", "codex", "claude"]
        ), CommandPaletteCommandContribution(
            commandId: "palette.openTerminalChatView",
            title: { _ in String(localized: "command.openTerminalChatView.title", defaultValue: "Open terminal as chat") },
            subtitle: { _ in String(localized: "command.newAgentChat.subtitle", defaultValue: "Agent Chat") },
            keywords: ["terminal", "chat", "view", "transcript", "gui", "agent", "claude", "codex"],
            when: { $0.bool(CommandPaletteContextKeys.panelIsTerminal) }
        )]
    }

    /// Registers the shared Agent Chat action path with the command palette.
    func registerAgentChatCommandPaletteHandler(_ registry: inout CommandPaletteHandlerRegistry) {
        registry.register(commandId: "palette.newAgentChat") {
            guard CmuxFeatureFlags.shared.isAgentChatUIEnabled else {
                NSSound.beep()
                return
            }
            guard let appDelegate = AppDelegate.shared else {
                NSSound.beep()
                return
            }
            if !appDelegate.executeConfiguredCmuxAction(
                id: CmuxSurfaceTabBarBuiltInAction.newAgentChat.configID,
                tabManager: tabManager,
                preferredWindow: appDelegate.mainWindow(for: windowId)
            ) {
                NSSound.beep()
            }
        }
        registerTerminalChatViewCommandPaletteHandler(&registry)
    }

    /// Registers the read-only chat view for the focused terminal's agent.
    func registerTerminalChatViewCommandPaletteHandler(_ registry: inout CommandPaletteHandlerRegistry) {
        registry.register(commandId: "palette.openTerminalChatView") {
            guard let context = focusedPanelContext, context.panel.panelType == .terminal else {
                NSSound.beep()
                return
            }
            context.workspace.openTerminalChatView(
                terminalPanelId: context.panelId,
                presentingWindow: AppDelegate.shared?.mainWindow(for: windowId)
            )
        }
    }
}
