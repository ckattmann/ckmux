import AppKit

extension Workspace {
    func performSurfaceTabBarNewAgentChatAction(presentingWindow: NSWindow?) {
        guard let owningTabManager else { return }
        _ = AppDelegate.shared?.executeConfiguredCmuxAction(
            id: CmuxSurfaceTabBarBuiltInAction.newAgentChat.configID,
            tabManager: owningTabManager,
            preferredWindow: presentingWindow
        )
    }

    /// Opens a read-only chat view of the agent running in a terminal panel.
    /// The agent-chat sidecar renders the agent's own transcript, so the
    /// terminal process stays the only agent.
    func openTerminalChatView(terminalPanelId: UUID, presentingWindow: NSWindow?) {
        guard let owningTabManager, let appDelegate = AppDelegate.shared else {
            NSSound.beep()
            return
        }
    }
}
