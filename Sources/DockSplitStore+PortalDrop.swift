import AppKit
import Bonsplit
import CmuxTerminal
import CmuxWorkspaces
import Foundation

/// Portal pane-drop routing for the Dock — the Dock equivalent of
/// `Workspace.portalPaneDropZone` / `performPortalSurfaceDrop`.
///
/// Dock terminals are portal-hosted and share `PaneDropTargetView` with the
/// main area. Without this, every tab dropped onto a Dock pane was routed to
/// the owning *workspace's* controller (so a Dock drag-to-split landed in the
/// main split area). `PaneDropTargetView` now diverts tab drops whose target
/// pane belongs to a Dock here instead.
extension DockSplitStore {
    /// Performs a tab drop targeting a Dock pane.
    /// - Internal drag (source pane is in this Dock): move within the Dock's
    ///   own controller.
    /// - External drag (source is the main area or another Dock): route through
    ///   `moveSurfaceIntoDock` so the live panel transfers in.
    @discardableResult
    func performPortalSurfaceDrop(
        tabId: UUID,
        sourcePaneId: UUID,
        targetPane paneId: PaneID,
        zone: DropZone
    ) -> Bool {
        guard !isRetired else { return false }
        let sourcePane = PaneID(id: sourcePaneId)

        guard containsPane(sourcePane.id) else {
            return AppDelegate.shared?.moveSurfaceIntoDock(
                sourceTabId: tabId,
                destinationDock: self,
                destination: PaneDropRouting.destination(
                    targetPane: paneId,
                    zone: zone
                )
            ) ?? false
        }

        // Internal Dock drag. A center drop onto the source pane is a no-op.
        if zone == .center, sourcePane == paneId { return true }
        let focusWindow = NSApp.keyWindow ?? NSApp.mainWindow
        noteKeyboardFocusIntent(window: focusWindow)
        let movedTab = TabID(uuid: tabId)
        let didMove = bonsplitController.moveTab(movedTab, toPane: paneId)
        if didMove {
            scheduleDockPortalReconcile(reason: "dock.portalPaneDrop")
        }
        return didMove
    }

    /// Creates a restore-aware Vault terminal in the requested Dock position.
    func performPortalVaultSessionDrop(
        entry: SessionEntry,
        destination: BonsplitController.ExternalTabDropRequest.Destination
    ) -> Bool {
        guard let launch = entry.resumeLaunch else { return false }
        let paneId: PaneID
        switch destination {
        case .insert(let pane, _), .split(let pane, _, _): paneId = pane
        }
        noteKeyboardFocusIntent(window: NSApp.keyWindow ?? NSApp.mainWindow)
        guard let panelId = newSurface(
            kind: .terminal,
            inPane: paneId,
            workingDirectory: launch.workingDirectory,
            initialInput: launch.initialInput,
            startupRestoreAgent: launch.startupRestoreAgent,
            focus: false
        ) else { return false }
        focusPanelFromDockInteraction(
            panelId,
            window: NSApp.keyWindow ?? NSApp.mainWindow
        )
        return true
    }

    /// Opens Finder files in the Dock-owned split tree. A file drop must never
    /// escape into the currently selected workspace merely because the Dock is
    /// presented alongside it.
    func handleExternalFileDrop(
        _ request: BonsplitController.ExternalFileDropRequest
    ) -> Bool {
        guard !isRetired else { return false }
        let filePaths = request.urls
            .filter(\.isFileURL)
            .map(\.path)
        guard !filePaths.isEmpty else { return false }

        switch request.destination {
        case .insert(let paneId, let index):
            return !openFilePreviewSurfaces(
                inPane: paneId,
                filePaths: filePaths,
                focus: true,
                targetIndex: index
            ).isEmpty

        case .split(let paneId, _, _):
            return !openFilePreviewSurfaces(
                inPane: paneId,
                filePaths: filePaths,
                focus: true
            ).isEmpty
        }
    }

    /// Opens file-preview tabs in one already-validated Dock pane.
    @discardableResult
    func openFilePreviewSurfaces(
        inPane paneId: PaneID,
        filePaths: [String],
        focus: Bool,
        targetIndex: Int? = nil
    ) -> [FilePreviewPanel] {
        guard !isRetired, containsPane(paneId.id) else { return [] }
        let previousFocus = focusedDockPaneSelection()
        var nextIndex = targetIndex
        var openedPanels: [FilePreviewPanel] = []
        for filePath in filePaths {
            guard let panel = newFilePreviewSurfaceInValidatedPane(
                inPane: paneId,
                filePath: filePath,
                targetIndex: nextIndex
            ) else {
                continue
            }
            openedPanels.append(panel)
            if let index = nextIndex {
                nextIndex = index + 1
            }
        }
        if focus, let finalPanel = openedPanels.last {
            focusPanelFromDockInteraction(
                finalPanel.id,
                window: NSApp.keyWindow ?? NSApp.mainWindow
            )
        } else {
            restoreDockPaneSelection(previousFocus)
        }
        return openedPanels
    }

    /// Creates one preview without performing a separate pane lookup or focus change.
    private func newFilePreviewSurfaceInValidatedPane(
        inPane paneId: PaneID,
        filePath: String,
        targetIndex: Int?
    ) -> FilePreviewPanel? {
        guard !isRetired else { return nil }
        let panel = FilePreviewPanel(
            workspaceId: workspaceId,
            filePath: filePath,
            fileContentChangeCoordinator: fileContentChangeCoordinator
        )
        panels[panel.id] = panel
        guard let tabId = bonsplitController.createTab(
            title: panel.displayTitle,
            icon: RenderableSystemSymbol.resolvedSurfaceTabIcon(panel.displayIcon),
            kind: SurfaceKind.filePreview.rawValue,
            isDirty: panel.isDirty,
            isPinned: false,
            inPane: paneId
        ) else {
            discardPanelOwnershipAndClose(panelId: panel.id)
            return nil
        }
        bindSurface(tabId, toPanelId: panel.id)
        if let targetIndex {
            _ = bonsplitController.reorderTab(tabId, toIndex: targetIndex)
        }
        installSubscription(for: panel)
        recordExplicitPanelCreation()
        return panel
    }
}
