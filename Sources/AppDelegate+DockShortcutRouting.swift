import AppKit
import Bonsplit
import CmuxPanes

extension KeyboardShortcutSettings.Action {
    /// Selects whether an action resolves through the Dock, responder, or main workspace.
    var dockShortcutRoutingDisposition:
        DockShortcutRoutingDisposition {
        switch self {
        case .triggerFlash, .nextSurface, .prevSurface,
             .moveSurfaceLeft, .moveSurfaceRight, .selectSurfaceByNumber,
             .focusHistoryBack, .focusHistoryForward, .focusHistoryLast,
             .renameTab, .closeTab, .closeOtherTabsInPane,
             .reopenClosedBrowserPanel, .newSurface, .toggleTerminalCopyMode,
             .focusTextBoxInput, .attachTextBoxFile, .sendCtrlFToTerminal,
             .pasteLastScreenshot, .clearScreenKeepScrollback, .find,
             .findNext, .findPrevious, .hideFind,
             .useSelectionForFind:
            .dockScoped

        case .commandPaletteNext, .commandPalettePrevious,
             .toggleChecklistItemComplete,
             .cycleTextBoxSubmitAction,
             .fileExplorerOpenSelection,
             .fileExplorerOpenSelectionFinderAlias,
             .saveFilePreview,
             .toggleFileEditorWordWrap,
             .browserZoomIn, .browserZoomOut, .browserZoomReset,
             .markdownZoomIn, .markdownZoomOut, .markdownZoomReset,
             .diffViewerScrollDown, .diffViewerScrollUp,
             .diffViewerScrollHalfPageDown,
             .diffViewerScrollHalfPageUp,
             .diffViewerScrollDownEmacs,
             .diffViewerScrollUpEmacs,
             .diffViewerScrollToBottom,
             .diffViewerScrollToTop,
             .diffViewerOpenFileSearch:
            .focusResolved

        case .openSettings, .openTeamPicker, .reloadConfiguration,
             .showHideAllWindows, .globalSearch, .newWindow,
             .closeWindow, .toggleFullScreen, .quit,
             .toggleSidebar, .focusSidebar, .showWindowHints,
             .newTab, .newLocalWorkspace, .saveLayoutTemplate,
             .openFolder, .reopenPreviousSession, .goToWorkspace,
             .commandPalette, .agentInbox, .showAllTerminals,
             .sendFeedback, .showNotifications, .jumpToUnread,
             .jumpToLastPrompt, .toggleUnread, .markOldestUnreadAndJumpNext,
             .markAllNotificationsRead, .clearAllNotifications, .focusRightSidebar,
             .switchRightSidebarToFiles, .switchRightSidebarToFind, .switchRightSidebarToSessions,
             .switchRightSidebarToFeed, .switchRightSidebarToDock, .nextSidebarTab,
             .prevSidebarTab, .nextSidebarTabInGroup, .prevSidebarTabInGroup,
             .moveWorkspaceUp, .moveWorkspaceDown, .selectWorkspaceByNumber,
             .renameWorkspace, .editWorkspaceDescription, .markWorkspaceDone,
             .cycleWorkspaceStatus, .closeWorkspace, .newWorkspaceGroup,
             .groupSelectedWorkspaces, .toggleFocusedWorkspaceGroupCollapsed, .reopenClosedWorkspace,
             .sizeTerminalToMyWindow, .increaseWorkspaceTerminalFontSize, .decreaseWorkspaceTerminalFontSize,
             .resetWorkspaceTerminalFontSize, .toggleCanvasLayout, .canvasRevealFocusedPane,
             .canvasOverview, .canvasZoomIn, .canvasZoomOut,
             .canvasZoomReset, .canvasTidy, .canvasAlignLeft,
             .canvasAlignRight, .canvasAlignTop, .canvasAlignBottom,
             .canvasEqualizeWidths, .canvasEqualizeHeights, .canvasDistributeHorizontally,
             .canvasDistributeVertically, .toggleRightSidebar, .findInDirectory,
             .openDiffViewer:
            .mainContainer
        }
    }
}

/// Routes "create a surface" keyboard shortcuts (New Terminal,
/// Split Right/Down) into the Dock when the Dock currently owns keyboard focus.
///
/// Without this, every creation shortcut targets the main content `tabManager`,
/// so pressing e.g. Cmd+Shift+L while a Dock pane is focused spawned a browser in
/// the main split tree instead of the Dock. Mirrors the existing focus-gated
/// routing in `closeFocusedDockPanelForCommand` (`Workspace+DockBrowserLookup.swift`):
/// the gate is `activeRightSidebarMode == .dock`, and the right-sidebar Dock is
/// that window's own Dock (`RightSidebarPanelView` renders the per-window store).
extension AppDelegate {
    /// The Dock store that should receive a creation/split shortcut when the Dock
    /// owns keyboard focus in `preferredWindow`, else `nil` (caller falls through
    /// to the main-area path).
    func focusedDockStoreForShortcut(preferredWindow: NSWindow?) -> DockSplitStore? {
        guard let context = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow) else {
            return nil
        }
        guard context.keyboardFocusCoordinator.activeRightSidebarMode == .dock else {
            return nil
        }
        // Dock mode showing means the right sidebar rendered this window's own
        // Dock (which created it), so this resolves the store already on screen.
        // No workspace-Dock fallback: the sidebar never renders one, so routing
        // a creation shortcut there would target an invisible tree.
        return windowDock(forWindowId: context.windowId)
    }

    func focusedDockStoreForShortcut(
        action: KeyboardShortcutSettings.Action,
        preferredWindow: NSWindow?
    ) -> DockSplitStore? {
        guard case .dockScoped =
            action.dockShortcutRoutingDisposition else {
            assertionFailure(
                "Non-Dock-scoped shortcut requested the Dock gate: " +
                    action.rawValue
            )
            return nil
        }
        return focusedDockStoreForShortcut(
            preferredWindow: preferredWindow
        )
    }

    /// Focuses the TextBox composer from a menu or command entrypoint. The
    /// terminal panel owns the same focus toggle as the keyboard shortcut:
    /// the first invocation reveals/focuses TextBox and the next returns focus
    /// to the terminal.
    @discardableResult
    func performFocusTextBoxInputShortcut(preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        if let dock = focusedDockStoreForShortcut(
            action: .focusTextBoxInput,
            preferredWindow: targetWindow
        ) {
            return dock.performShortcutCommand(.focusTextBoxInput)
        }
        return activeTabManagerForCommands(preferredWindow: targetWindow)?
            .focusFocusedTerminalTextBoxInputOrTerminal() ?? false
    }

    /// Creates a New Terminal surface in the focused Dock pane.
    /// Returns the created Dock panel id when handled, or `nil` to fall through to
    /// the main-area creation path.
    @discardableResult
    func routeCreateToFocusedDock(
        _ kind: DockSurfaceKind,
        focusAddressBar: Bool,
        action: KeyboardShortcutSettings.Action,
        preferredWindow: NSWindow?
    ) -> UUID? {
        guard let store = focusedDockStoreForShortcut(
                  action: action,
                  preferredWindow: preferredWindow
              ),
              let pane = store.resolvePane(requestedPaneID: nil),
              let panelId = store.newSurfaceFromDockAffordance(
                  kind: kind,
                  inPane: pane,
                  window: preferredWindow
              ) else {
            return nil
        }
        return panelId
    }

    /// Executes a semantic surface/focus command when the Dock owns keyboard
    /// focus. Callers invoke this from the command's existing dispatcher
    /// position so configured and compatibility shortcuts keep the same
    /// conflict precedence as the main area.
    func performFocusedDockShortcut(
        _ command: DockShortcutCommand,
        action: KeyboardShortcutSettings.Action,
        event: NSEvent
    ) -> Bool {
        guard let store = focusedDockStoreForShortcut(
            action: action,
            preferredWindow: event.window
        ) else {
            return false
        }
        if command.isFocusHistoryNavigation, !store.focusHistoryIncludesPanesAndTabs {
            return false
        }
        if !store.performShortcutCommand(command) { NSSound.beep() }
        return true
    }

    /// Toggles terminal copy mode from a non-keyboard entrypoint (command
    /// palette): the focused Dock terminal first, then the focused main-area
    /// terminal, matching the `toggleTerminalCopyMode` shortcut.
    ///
    /// - Returns: Whether a focused terminal toggled copy mode.
    @discardableResult
    func performToggleTerminalCopyModeShortcut(preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        if let dock = focusedDockStoreForShortcut(
            action: .toggleTerminalCopyMode,
            preferredWindow: targetWindow
        ) {
            return dock.performShortcutCommand(.toggleTerminalCopyMode)
        }
        return activeTabManagerForCommands(preferredWindow: targetWindow)?
            .toggleFocusedTerminalCopyMode() ?? false
    }

    func matchesLegacyNextSurfaceShortcut(event: NSEvent) -> Bool {
        matchTabShortcut(
            event: event,
            shortcut: StoredShortcut(key: "\t", command: false, shift: false, option: false, control: true)
        )
    }

    func matchesLegacyPreviousSurfaceShortcut(event: NSEvent) -> Bool {
        matchTabShortcut(
            event: event,
            shortcut: StoredShortcut(key: "\t", command: false, shift: true, option: false, control: true)
        )
    }
}
