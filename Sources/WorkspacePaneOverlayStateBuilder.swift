import AppKit
import Bonsplit
import CmuxNotifications

/// Builds the window's workspace pane overlay (the active pane border) from the
/// selected workspace, in the coordinate space of the overlay's canvas.
///
/// The SwiftUI leaf reads ``inputs`` to establish all model dependencies.
/// The coordinator compares those inputs and AppKit geometry before calling
/// ``state(for:)``; this type owns projection, not refresh scheduling.
@MainActor
struct WorkspacePaneOverlayStateBuilder {
    let tabManager: TabManager
    let sidebarUnread: SidebarUnreadModel
    let notificationStore: TerminalNotificationStore
    let settings: WorkspacePaneOverlaySettings

    /// Captures render dependencies without defaults I/O or AppKit mutation.
    var inputs: WorkspacePaneOverlayInputs {
        var result = WorkspacePaneOverlayInputs(settings: settings)
        guard let workspace = tabManager.selectedWorkspace else { return result }
        result.workspaceId = workspace.id
        result.workspaceIdentity = ObjectIdentifier(workspace)
        result.isCanvas = workspace.layoutMode == .canvas
        result.selectionRevision = workspace.paneOverlaySelectionRevision
        guard shouldShowActivePaneBorder(for: workspace) else {
            return result
        }
        // Do not call Bonsplit's live layout snapshot from the SwiftUI input
        // read. That walks every pane's tabs and would subscribe this leaf to
        // title animation updates. Geometry callbacks refresh this cached
        // snapshot before an admitted render.
        let layout = workspace.paneLayoutSnapshot
        // Snapshot timestamps are sampling metadata, not rendering inputs.
        result.layout = layout.map {
            LayoutSnapshot(containerFrame: $0.containerFrame, panes: $0.panes,
                           focusedPaneId: $0.focusedPaneId, timestamp: 0)
        }
        if let focusedPaneId = layout?.focusedPaneId,
           let focusedPane = layout?.panes.first(where: { $0.paneId == focusedPaneId }),
           let selected = focusedPane.selectedTabId.flatMap(UUID.init(uuidString:)) {
            result.focusedPanelId = workspace.panelIdFromSurfaceId(TabID(uuid: selected))
        }
        var visiblePanelIds = Set(layout?.panes.compactMap { pane -> UUID? in
            guard let tab = pane.selectedTabId.flatMap(UUID.init(uuidString:)) else { return nil }
            return workspace.panelIdFromSurfaceId(TabID(uuid: tab))
        } ?? [])
        if let id = result.focusedPanelId { visiblePanelIds.insert(id) }
        for id in visiblePanelIds {
            if let panel = workspace.panels[id] { result.panelIdentities[id] = ObjectIdentifier(panel) }
        }
        return result
    }

    private func shouldShowActivePaneBorder(for workspace: Workspace) -> Bool {
        settings.activePaneBorderColorHex != nil
            && workspace.layoutMode != .canvas
            && !settings.rightSidebarOwnsInputFocus
            && workspace.bonsplitController.allPaneIds.count > 1
    }

    /// The overlay for the selected workspace, or `nil` when the active pane border does not apply.
    func state(for window: NSWindow) -> WorkspacePaneOverlayRenderState? {
        guard let workspace = tabManager.selectedWorkspace else { return nil }
        guard shouldShowActivePaneBorder(for: workspace) else { return nil }

        let layoutSnapshot = WorkspaceContentView.effectivePaneLayoutSnapshot(
            cachedSnapshot: workspace.paneLayoutSnapshot,
            liveSnapshot: workspace.bonsplitController.layoutSnapshot()
        )
        let contentView = WindowWorkspacePaneOverlayController.controller(
            for: window,
            createIfNeeded: true
        )?.coordinateReferenceView ?? window.contentView

        guard let activePaneBorderRect = activePaneBorderRect(
            for: workspace, layoutSnapshot: layoutSnapshot, contentView: contentView
        ) else { return nil }
        return WorkspacePaneOverlayRenderState(
            workspaceId: workspace.id,
            unreadRects: [],
            flashRect: nil,
            activePaneBorderRect: activePaneBorderRect,
            activePaneBorderColorHex: settings.activePaneBorderColorHex,
            flashToken: 0,
            flashReason: nil,
            workspaceAttentionColor: settings.workspaceAttentionColor
        )
    }

    private func activePaneBorderRect(
        for workspace: Workspace,
        layoutSnapshot: LayoutSnapshot?,
        contentView: NSView?
    ) -> CGRect? {
        guard let panelId = workspace.focusedPanelId,
              let panel = workspace.panels[panelId] else { return nil }
        let paneRect = WorkspaceContentView.workspacePaneWindowOverlayRect(
            layoutSnapshot: layoutSnapshot,
            paneId: workspace.paneId(forPanelId: panelId)
        )
        let exactRect = contentView.flatMap { ContentView.workspacePaneExactRect(for: panel, in: $0) }
        return WorkspaceContentView.paneOverlayGeometry.preferredWindowOverlayRect(
            exactRect: exactRect,
            paneRect: paneRect
        )
    }
}
