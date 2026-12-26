import Bonsplit
import CmuxControlSocket
import CmuxSurfaceCatalogModel
import Foundation
import WebKit

/// The one place that turns a ``SurfaceDestination`` into a pane. Providers call it to
/// materialize a projection; it maps the destination onto the same `surface.split` /
/// `surface.create` machinery the CLI uses, so a drop from the sidebar lands exactly where a
/// drop of a Vault session or a file would.
///
/// Focus policy (`cmux-socket-policy`): `focus: false` never activates the app, raises a
/// window, or moves selection; the pane is created quietly behind the current focus.
@MainActor
enum SurfacePaneFactory {
    enum FactoryError: Error, LocalizedError {
        case workspaceNotFound(UUID)
        case paneNotFound(String)
        case creationFailed(String)
        /// Split admission had no room to divide the target pane.
        case noSpace

        var errorDescription: String? {
            switch self {
            case .workspaceNotFound(let id): return "Workspace \(id.uuidString) was not found."
            case .paneNotFound(let id): return "Pane \(id) was not found."
            case .creationFailed(let detail): return "Could not create the pane: \(detail)"
            case .noSpace: return String(localized: "surface.split.noSpace", defaultValue: "There is no room to split this pane.")
            }
        }
    }

    /// A terminal pane running `initialCommand` (nil → the login shell) at the destination.
    static func makeTerminalPane(
        initialCommand: String?,
        initialInput: String? = nil,
        workingDirectory: String?,
        at destination: SurfaceDestination,
        focus: Bool
    ) throws -> (workspaceID: UUID, panelID: UUID) {
        try create(typeRaw: "terminal", url: nil, initialCommand: initialCommand, initialInput: initialInput, workingDirectory: workingDirectory, at: destination, focus: focus)
    }

    /// The URL a browser pane opens with when its real URL is still being resolved; the
    /// caller fills the pane with ``SurfaceBrowserPlaceholder`` content and navigates later.
    static let blankURL = URL(string: "about:blank")!

    /// Selects the workspace and focuses the pane, the way `surface.focus` does — an explicit
    /// focus-intent operation that still never activates the app.
    static func focus(panelID: UUID, in workspaceID: UUID) {
        // AppKit focus-intent bookkeeping is optional. Socket/headless and
        // windowless workspaces still need the shared control-socket focus
        // operation below.
        if let appDelegate = AppDelegate.shared,
           let manager = appDelegate.tabManagerFor(tabId: workspaceID),
           let workspace = manager.tabs.first(where: { $0.id == workspaceID }),
           workspace.controlSurfaceTarget(for: panelID) != nil,
           let windowID = appDelegate.windowId(for: manager),
           let targetWindow = appDelegate.mainWindow(for: windowID) {
            appDelegate.noteMainPanelKeyboardFocusIntent(
                workspaceId: workspaceID,
                panelId: panelID,
                in: targetWindow
            )
        }
        _ = TerminalController.shared.controlSurfaceFocus(routing: routing(workspaceID: workspaceID), surfaceID: panelID)
    }

    /// Closes a pane the app is replacing or discarding itself (a restored placeholder a
    /// provider replaced, the loser of an open race, the panes of a killed terminal). That
    /// end is never a layout edit on the machine, unlike a pane the person closes.
    static func close(panelID: UUID, in workspaceID: UUID) {
        SurfaceCatalog.shared.withProjectionEndReason(for: [panelID], reason: .replaced) {
            _ = TerminalController.shared.controlSurfaceClose(routing: routing(workspaceID: workspaceID), surfaceID: panelID, hasSurfaceIDParam: true)
        }
    }

    /// A pane an agent or script opened without focus gets the unread dot, so the person
    /// sees that something landed without being pulled to it. It uses the restored-unread
    /// indicator, which clears when the person selects the workspace, clicks the pane or
    /// types in it; a manual mark-unread would survive everything but typing. The pane the
    /// person is already looking at is left alone.
    static func markOpenedInBackground(panelID: UUID, in workspaceID: UUID) {
        guard let workspace = workspace(id: workspaceID), workspace.panels[panelID] != nil else { return }
        if workspace.owningTabManager?.selectedTabId == workspaceID, workspace.focusedPanelId == panelID { return }
        workspace.restorePanelUnreadIndicator(panelID)
    }

    /// The pane (Bonsplit id) that hosts a panel, for re-projecting in place.
    static func paneID(ofPanel panelID: UUID, in workspaceID: UUID) -> String? {
        guard let workspace = workspace(id: workspaceID) else { return nil }
        return workspace.paneId(forPanelId: panelID)?.id.uuidString
    }

    // MARK: - internals

    private static func routing(workspaceID: UUID) -> ControlRoutingSelectors {
        ControlRoutingSelectors(
            hasWindowIDParam: false,
            windowID: nil,
            groupID: nil,
            workspaceID: workspaceID,
            surfaceID: nil,
            paneID: nil
        )
    }

    private static func workspace(id: UUID) -> Workspace? {
        AppDelegate.shared?.tabManagerFor(tabId: id)?.tabs.first { $0.id == id }
    }

    /// The surface a split is anchored on: the selected panel of the target pane.
    private static func anchorSurface(paneID: String, in workspace: Workspace) throws -> UUID {
        guard let uuid = UUID(uuidString: paneID) else { throw FactoryError.paneNotFound(paneID) }
        // Resolve the pane the way every socket command does: Bonsplit owns the PaneID
        // values, so look the UUID up among the workspace's live panes instead of
        // synthesizing one.
        guard let located = TerminalController.shared.v2LocatePane(uuid), located.workspace.id == workspace.id,
              let selected = workspace.selectedPanelForPaneDrop(in: located.paneId) else {
            throw FactoryError.paneNotFound(paneID)
        }
        return selected.panelId
    }

    private static func create(
        typeRaw: String,
        url: String?,
        initialCommand: String?,
        initialInput: String? = nil,
        workingDirectory: String?,
        at destination: SurfaceDestination,
        focus: Bool,
        browserCreationPolicy: Workspace.BrowserPanelCreationPolicy = .automationPreload
    ) throws -> (workspaceID: UUID, panelID: UUID) {
        let workspaceID = destination.workspaceID
        guard let workspace = workspace(id: workspaceID) else { throw FactoryError.workspaceNotFound(workspaceID) }
        let controller = TerminalController.shared
        let routing = routing(workspaceID: workspaceID)
        // The create/split handlers honor a focus request only inside a socket command
        // whose policy allows focus (`v2FocusAllowed`); with no command active the
        // stack is empty and the request is dropped, so a Cmd+T / Cmd+D / sidebar
        // gesture would add the tab without selecting it. `focus` is the caller's
        // already-decided intent, so run the handler under a frame carrying it. A
        // frame already on the stack is a socket command's policy and still wins: a
        // command that may not move focus cannot regain it through the factory.
        // Activation stays suppressed either way (`shouldSuppressSocketCommandActivation`).
        let outerAllowsFocus = TerminalController.currentSocketCommandFocusAllowanceStack().last ?? true
        return try TerminalController.withSocketCommandPolicyStack([focus && outerAllowsFocus]) {
            switch destination {
            case .tab(_, let paneID, _):
                guard let requestedPane = UUID(uuidString: paneID) else { throw FactoryError.paneNotFound(paneID) }
                return try tab(controller: controller, routing: routing, typeRaw: typeRaw, url: url, initialCommand: initialCommand, initialInput: initialInput, workingDirectory: workingDirectory, requestedPane: requestedPane, focus: focus, browserCreationPolicy: browserCreationPolicy)
            case .workspace(_, .tab):
                return try tab(controller: controller, routing: routing, typeRaw: typeRaw, url: url, initialCommand: initialCommand, initialInput: initialInput, workingDirectory: workingDirectory, requestedPane: nil, focus: focus, browserCreationPolicy: browserCreationPolicy)
            case .split(_, let paneID, let direction):
                let anchor = try anchorSurface(paneID: paneID, in: workspace)
                return try split(controller: controller, routing: routing, typeRaw: typeRaw, url: url, initialCommand: initialCommand, initialInput: initialInput, workingDirectory: workingDirectory, direction: direction, anchor: anchor, focus: focus, browserCreationPolicy: browserCreationPolicy)
            case .workspace(_, .split):
                return try split(controller: controller, routing: routing, typeRaw: typeRaw, url: url, initialCommand: initialCommand, initialInput: initialInput, workingDirectory: workingDirectory, direction: .right, anchor: nil, focus: focus, browserCreationPolicy: browserCreationPolicy)
            }
        }
    }

    private static func tab(
        controller: TerminalController,
        routing: ControlRoutingSelectors,
        typeRaw: String,
        url: String?,
        initialCommand: String?,
        initialInput: String?,
        workingDirectory: String?,
        requestedPane: UUID?,
        focus: Bool,
        browserCreationPolicy: Workspace.BrowserPanelCreationPolicy
    ) throws -> (workspaceID: UUID, panelID: UUID) {
        let resolution = controller.controlSurfaceCreate(
            routing: routing,
            inputs: ControlSurfaceCreateInputs(
                typeRaw: typeRaw,
                providerRaw: nil,
                rendererRaw: nil,
                urlRaw: url,
                workingDirectory: workingDirectory,
                initialCommand: initialCommand,
                initialInput: initialInput,
                tmuxStartCommand: nil,
                remotePTYSessionID: nil,
                remoteContextRaw: nil,
                startupEnvironment: [:],
                // Bonsplit appends a new tab to the pane; no pane drop in the app honors
                // the drop index, so it is not honored here either.
                requestedPaneID: requestedPane,
                requestedFocus: focus
            ),
            browserCreationPolicy: browserCreationPolicy
        )
        if case .created(_, let createdWorkspaceID, _, let surfaceID, _) = resolution {
            return (createdWorkspaceID, surfaceID)
        }
        throw FactoryError.creationFailed("\(resolution)")
    }

    private static func split(
        controller: TerminalController,
        routing: ControlRoutingSelectors,
        typeRaw: String,
        url: String?,
        initialCommand: String?,
        initialInput: String?,
        workingDirectory: String?,
        direction: SurfaceSplitDirection,
        anchor: UUID?,
        focus: Bool,
        browserCreationPolicy: Workspace.BrowserPanelCreationPolicy
    ) throws -> (workspaceID: UUID, panelID: UUID) {
        let resolution = controller.controlSurfaceSplit(
            routing: routing,
            inputs: ControlSurfaceSplitInputs(
                directionRaw: direction.rawValue,
                typeRaw: typeRaw,
                urlRaw: url,
                requestedSourceSurfaceID: anchor,
                workingDirectory: workingDirectory,
                initialCommand: initialCommand,
                initialInput: initialInput,
                tmuxStartCommand: nil,
                remotePTYSessionID: nil,
                remoteContextRaw: nil,
                startupEnvironment: [:],
                clientUnsupportedRemoteTmuxOptions: [],
                requestedFocus: focus,
                initialDividerPosition: nil
            ),
            browserCreationPolicy: browserCreationPolicy
        )
        if case .created(_, let createdWorkspaceID, _, let surfaceID, _) = resolution {
            return (createdWorkspaceID, surfaceID)
        }
        // Typed so a user gesture can choose another placement; layout replay
        // and socket callers still see the split refused.
        if case .noSpace = resolution { throw FactoryError.noSpace }
        throw FactoryError.creationFailed("\(resolution)")
    }
}
