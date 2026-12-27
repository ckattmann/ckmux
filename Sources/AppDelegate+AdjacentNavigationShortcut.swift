import AppKit

extension AppDelegate {
    /// Routes adjacent surface navigation and surface/workspace reordering through
    /// the main-window context selected for the key event.
    func handleAdjacentNavigationShortcut(event: NSEvent) -> Bool {
        let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager
            ?? tabManager
        if matchConfiguredShortcut(event: event, action: .nextSurface) {
            if performFocusedDockShortcut(
                .selectNextSurface,
                action: .nextSurface,
                event: event
            ) {
                return true
            }
            routedTabs?.selectNextSurface()
            return true
        }
        if matchConfiguredShortcut(event: event, action: .prevSurface) {
            if performFocusedDockShortcut(
                .selectPreviousSurface,
                action: .prevSurface,
                event: event
            ) {
                return true
            }
            routedTabs?.selectPreviousSurface()
            return true
        }
        if matchConfiguredShortcut(event: event, action: .moveSurfaceLeft) {
            if performFocusedDockShortcut(
                .moveSurface(offset: -1),
                action: .moveSurfaceLeft,
                event: event
            ) {
                return true
            }
            routedTabs?.selectedWorkspace?.moveSelectedSurface(by: -1)
            return true
        }
        if matchConfiguredShortcut(event: event, action: .moveSurfaceRight) {
            if performFocusedDockShortcut(
                .moveSurface(offset: 1),
                action: .moveSurfaceRight,
                event: event
            ) {
                return true
            }
            routedTabs?.selectedWorkspace?.moveSelectedSurface(by: 1)
            return true
        }
        if matchConfiguredShortcut(event: event, action: .moveWorkspaceUp) {
            routedTabs?.moveSelectedWorkspace(by: -1)
            return true
        }
        if matchConfiguredShortcut(event: event, action: .moveWorkspaceDown) {
            routedTabs?.moveSelectedWorkspace(by: 1)
            return true
        }
        return false
    }
}
