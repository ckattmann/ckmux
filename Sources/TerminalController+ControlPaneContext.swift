import AppKit
import Bonsplit
import CmuxControlSocket
import CmuxPanes
import Foundation

/// Pane-domain witnesses keep app-coupled topology resolution in the app while
/// the main-actor coordinator owns command parsing and response shaping.
extension TerminalController: ControlPaneContext {
    func controlPaneRoutingResolvesTabManager(routing: ControlRoutingSelectors) -> Bool {
        resolveTabManager(routing: routing) != nil
    }

    func controlPaneSurfaceNotFoundMessage() -> String {
        String(localized: "socket.pane.error.surfaceNotFound", defaultValue: "Surface not found")
    }

    // MARK: - Routing helpers

    /// The routing twin of the legacy `v2ResolveWorkspace(params:tabManager:)`,
    /// reading the selectors the coordinator already resolved.
    private func resolveWorkspace(
        routing: ControlRoutingSelectors,
        tabManager: TabManager
    ) -> Workspace? {
        if let wsId = routing.workspaceID {
            guard !AppDelegate.isWindowDockRoutingId(wsId) else { return nil }
            return tabManager.tabs.first(where: { $0.id == wsId })
        }
        if let surfaceId = routing.surfaceID {
            if let workspace = tabManager.tabs.first(where: { $0.panels[surfaceId] != nil }) {
                return workspace
            }
            guard windowDockContainingPanel(surfaceId) == nil else { return nil }
            return nil
        }
        if let paneId = routing.paneID {
            if let located = v2LocatePane(paneId) {
                guard located.tabManager === tabManager else { return nil }
                return located.workspace
            }
            guard windowDockContainingPane(paneId) == nil else { return nil }
            if let located = locateDockPane(paneId), located.tabManager === tabManager {
                return located.workspace
            }
        }
        guard let wsId = tabManager.selectedTabId else { return nil }
        return tabManager.tabs.first(where: { $0.id == wsId })
    }

    // MARK: - list

    func controlPaneList(routing: ControlRoutingSelectors) -> ControlPaneListSnapshot? {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return nil
        }
        if let dock = windowDockForRouting(routing, tabManager: tabManager) {
            return controlDockPaneList(dock: dock, tabManager: tabManager)
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else { return nil }

        let snapshot = ws.bonsplitController.layoutSnapshot()
        return ControlPaneListSnapshot(
            workspaceID: ws.id,
            windowID: v2ResolveWindowId(tabManager: tabManager),
            panes: controlPaneSummaries(workspace: ws, snapshot: snapshot) +
                controlTopologyDocks(workspace: ws, tabManager: tabManager)
                .flatMap { controlDockPaneSummaries(dock: $0, includePixelFrames: false) },
            containerWidth: snapshot.containerFrame.width,
            containerHeight: snapshot.containerFrame.height
        )
    }

    // MARK: - focus

    func controlPaneFocus(
        routing: ControlRoutingSelectors,
        paneID: UUID
    ) -> ControlPaneFocusResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        if let dock = windowDockForRouting(routing, tabManager: tabManager) {
            guard let paneId = dock.bonsplitController.allPaneIds.first(where: { $0.id == paneID }) else {
                return .paneNotFound(paneID)
            }
            guard focusAndRevealWindowDock(for: dock, fallback: tabManager) else {
                return .dockUnavailable(message: dockFocusUnavailableMessage())
            }
            dock.focusPaneFromDockInteraction(paneId, window: nil)
            return .focused(windowID: dockResultWindowId(for: dock, tabManager: tabManager), workspaceID: dock.workspaceId, paneID: paneId.id)
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }
        return controlPaneFocus(workspace: ws, paneID: paneID, tabManager: tabManager)
    }

    // MARK: - surfaces

    func controlPaneSurfaces(
        routing: ControlRoutingSelectors,
        paneID: UUID?
    ) -> ControlPaneSurfacesSnapshot? {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return nil
        }
        if let dock = windowDockForRouting(routing, tabManager: tabManager) {
            return controlDockPaneSurfaces(
                dock: dock,
                paneID: paneID,
                tabManager: tabManager
            )
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else { return nil }
        if let paneID,
           let dock = ws._dockSplit,
           dock.containsPane(paneID) {
            return controlDockPaneSurfaces(
                dock: dock,
                paneID: paneID,
                tabManager: tabManager
            )
        }

        return controlPaneSurfaces(workspace: ws, paneID: paneID, tabManager: tabManager)
    }

    // MARK: - create

    private func panelType(forRawToken raw: String) -> PanelType? { v2PanelType(rawToken: raw) }

    // MARK: - resize

    // MARK: - swap

    // MARK: - break

    func controlPaneBreak(
        routing: ControlRoutingSelectors,
        paneID: UUID?,
        surfaceID: UUID?,
        requestedFocus: Bool
    ) -> ControlPaneBreakResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        let focus = v2FocusAllowed(requested: requestedFocus)
        guard let sourceWorkspace = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }

        if let surfaceID {
        }
        let sourcePane: PaneID? = {
            if let paneID {
                return sourceWorkspace.bonsplitController.allPaneIds.first(where: { $0.id == paneID })
            }
            return sourceWorkspace.bonsplitController.focusedPaneId
        }()

        let resolvedSurfaceId: UUID? = {
            if let surfaceID { return surfaceID }
            if let sourcePane,
               let selected = sourceWorkspace.bonsplitController.selectedTab(inPane: sourcePane) {
                return sourceWorkspace.panelIdFromSurfaceId(selected.id)
            }
            return sourceWorkspace.focusedPanelId
        }()
        guard let surfaceId = resolvedSurfaceId else {
            return .noSourceSurface
        }
        guard sourceWorkspace.panels[surfaceId] != nil else {
            return .surfaceNotFound(surfaceId)
        }
        let sourceIndex = sourceWorkspace.indexInPane(forPanelId: surfaceId)
        let sourcePaneForRollback = sourceWorkspace.paneId(forPanelId: surfaceId)

        guard let detached = sourceWorkspace.detachSurface(panelId: surfaceId) else {
            return .detachFailed
        }

        guard let destinationWorkspace = tabManager.addWorkspace(
            fromDetachedSurface: detached,
            select: focus
        ) else {
            if let sourcePaneForRollback {
                _ = sourceWorkspace.attachDetachedSurface(
                    detached,
                    inPane: sourcePaneForRollback,
                    atIndex: sourceIndex,
                    focus: true
                )
            }
            return .createWorkspaceFailed
        }
        guard let destinationPaneId = destinationWorkspace.paneId(forPanelId: surfaceId)?.id else {
            return .destinationPaneUnresolved(workspaceID: destinationWorkspace.id, surfaceID: surfaceId)
        }
        let windowId = v2ResolveWindowId(tabManager: tabManager)
        return .broken(
            windowID: windowId,
            workspaceID: destinationWorkspace.id,
            paneID: destinationPaneId,
            surfaceID: surfaceId
        )
    }

    // MARK: - join

    func controlPaneJoin(
        targetPaneID: UUID,
        surfaceID: UUID?,
        sourcePaneID: UUID?,
        hasFocusParam: Bool,
        focus: Bool
    ) -> ControlPaneJoinResolution {
        var resolvedSurfaceId = surfaceID
        if resolvedSurfaceId == nil, let sourcePaneID {
            guard let sourceLocated = v2LocatePane(sourcePaneID),
                  let selected = sourceLocated.workspace.bonsplitController.selectedTab(inPane: sourceLocated.paneId),
                  let selectedSurface = sourceLocated.workspace.panelIdFromSurfaceId(selected.id) else {
                return .sourceSurfaceUnresolved(sourcePaneID: sourcePaneID)
            }
            resolvedSurfaceId = selectedSurface
        }
        guard let surfaceId = resolvedSurfaceId else {
            return .missingSurface
        }

        var moveParams: [String: Any] = [
            "surface_id": surfaceId.uuidString,
            "pane_id": targetPaneID.uuidString,
        ]
        if hasFocusParam {
            moveParams["focus"] = focus
        }
        return .moved(v2SurfaceMoveControlResult(params: moveParams))
    }

    /// Runs the legacy `v2SurfaceMove` and bridges its Foundation-shaped
    /// `V2CallResult` to the typed `ControlCallResult`, so `pane.join` forwards the surface-move
    /// outcome byte-faithfully. `v2SurfaceMove` is currently `private`; the
    /// integrator must relax it to at least `internal` (it lives in
    /// `TerminalController.swift`, which this extension cannot reach while
    /// `private`).
    private func v2SurfaceMoveControlResult(params: [String: Any]) -> ControlCallResult {
        switch v2SurfaceMove(params: params) {
        case let .ok(payload):
            return .ok(JSONValue(foundationObject: payload) ?? .object([:]))
        case let .err(code, message, data):
            return .err(
                code: code,
                message: message,
                data: data.flatMap { JSONValue(foundationObject: $0) }
            )
        }
    }

    // MARK: - last
}

/// Where a `surface.create` request should land: the main-area
/// workspace, or the app-wide right-sidebar Dock.
enum ControlPlacementResolution: Equatable {
    case workspace
    case dock
    case invalid(String)
}

/// Resolves the raw `placement` param. Absent → `.workspace`; `dock` → `.dock`;
/// any other non-empty value → `.invalid`. Shared by the pane and surface
/// create paths.
func resolveControlPlacement(_ raw: String?) -> ControlPlacementResolution {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
          !trimmed.isEmpty else {
        return .workspace
    }
    switch trimmed {
    case "workspace", "main", "content", "split":
        return .workspace
    case "dock", "rightsidebardock", "right-sidebar-dock", "sidebar":
        return .dock
    default:
        return .invalid(raw ?? trimmed)
    }
}
