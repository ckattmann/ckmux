internal import Foundation

/// The pane domain (`pane.*`), lifted byte-faithfully from the former
/// `TerminalController.v2Pane*` bodies. Each payload is built directly as a
/// ``JSONValue`` (the typed twin of the legacy `[String: Any]` dictionaries);
/// the resulting Foundation object is identical, so the encoded wire bytes
/// match. The coordinator owns the param parsing and ref minting; the app-coupled
/// work (Bonsplit layout, split creation/resize, surface moves) runs behind the
/// ``ControlPaneContext`` seam.
extension ControlCommandCoordinator {

    /// Runs one decoded request if it belongs to the pane domain, returning the
    /// typed result; returns `nil` otherwise so the caller can fall through. The
    /// integrator calls this from the core `handle`.
    ///
    /// - Parameter request: The decoded request envelope.
    /// - Returns: The command result, or `nil` if not a pane method.
    func handlePane(_ request: ControlRequest) -> ControlCallResult? {
        switch request.method {
        case "pane.list":
            // Worker-lane resolution read (tranche D): the nonisolated body is
            // shared with the socket dispatcher's worker lane; from this
            // main-actor dispatch its hop collapses inline.
            return paneList(request.params, context: context)
        case "pane.focus":
            return paneFocus(request.params)
        case "pane.surfaces":
            return paneSurfaces(request.params, context: context)
        case "pane.break":
            return paneBreak(request.params)
        case "pane.join":
            return paneJoin(request.params)
        default:
            return nil
        }
    }

    // MARK: - list

    /// The per-row refs of one `pane.list` item, minted in the row's literal
    /// order (pane, surface_refs array, selected surface).
    private struct PaneListRowRefs: Sendable {
        let paneRef: JSONValue
        let surfaceRefs: [JSONValue]
        let selectedSurfaceRef: JSONValue
    }

    /// The `pane.list` hop outcome.
    private enum PaneListHopOutcome: Sendable {
        case tabManagerUnavailable
        case workspaceNotFound
        case listed(
            snapshot: ControlPaneListSnapshot,
            paneRefs: [PaneListRowRefs],
            workspaceRef: JSONValue,
            windowRef: JSONValue
        )
    }

    /// `pane.list` — the resolved workspace's pane layout.
    ///
    /// Worker-lane resolution read (tranche D of issue #5757): routing
    /// resolution, the snapshot witness (whose `ghostty_surface_size` reads
    /// must stay on main), and ref minting take ONE `controlResolveOnMain` hop
    /// (which refreshes known refs first, exactly like the main-lane dispatch
    /// preamble); the per-pane JSON row build and the reply encode run on the
    /// calling socket-worker thread. Refs mint in the payload's literal order
    /// (per row: pane, surface_refs, selected surface; then workspace, then
    /// window).
    nonisolated func paneList(
        _ params: [String: JSONValue],
        context: (any ControlCommandContext)?
    ) -> ControlCallResult {
        guard let context else {
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        }
        let outcome: PaneListHopOutcome = context.controlResolveOnMain { seam in
            let routing = self.routingSelectors(params)
            guard seam.controlPaneRoutingResolvesTabManager(routing: routing) else {
                return .tabManagerUnavailable
            }
            guard let snapshot = seam.controlPaneList(routing: routing) else {
                return .workspaceNotFound
            }
            let paneRefs = snapshot.panes.map { pane in
                PaneListRowRefs(
                    paneRef: self.ref(.pane, pane.paneID),
                    surfaceRefs: pane.surfaceIDs.map { self.ref(.surface, $0) },
                    selectedSurfaceRef: self.ref(.surface, pane.selectedSurfaceID)
                )
            }
            return .listed(
                snapshot: snapshot,
                paneRefs: paneRefs,
                workspaceRef: self.ref(.workspace, snapshot.workspaceID),
                windowRef: self.ref(.window, snapshot.windowID)
            )
        }
        switch outcome {
        case .tabManagerUnavailable:
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        case .workspaceNotFound:
            return .err(code: "not_found", message: "Workspace not found", data: nil)
        case let .listed(snapshot, paneRefs, workspaceRef, windowRef):
            return paneListPayload(
                snapshot: snapshot,
                paneRefs: paneRefs,
                workspaceRef: workspaceRef,
                windowRef: windowRef
            )
        }
    }

    /// The off-main `pane.list` payload build over the hop's snapshot and
    /// pre-minted refs.
    private nonisolated func paneListPayload(
        snapshot: ControlPaneListSnapshot,
        paneRefs: [PaneListRowRefs],
        workspaceRef: JSONValue,
        windowRef: JSONValue
    ) -> ControlCallResult {
        let panes: [JSONValue] = snapshot.panes.enumerated().map { index, pane in
            var dict: [String: JSONValue] = [
                "id": .string(pane.paneID.uuidString),
                "ref": paneRefs[index].paneRef,
                "index": .int(Int64(index)),
                "focused": .bool(pane.isFocused),
                "surface_ids": .array(pane.surfaceIDs.map { .string($0.uuidString) }),
                "surface_refs": .array(paneRefs[index].surfaceRefs),
                "selected_surface_id": orNull(pane.selectedSurfaceID?.uuidString),
                "selected_surface_ref": paneRefs[index].selectedSurfaceRef,
                "surface_count": .int(Int64(pane.surfaceIDs.count)),
            ]
            if let frame = pane.pixelFrame {
                dict["pixel_frame"] = .object([
                    "x": .double(frame.x),
                    "y": .double(frame.y),
                    "width": .double(frame.width),
                    "height": .double(frame.height),
                ])
            }
            if let grid = pane.gridSize {
                dict["columns"] = .int(Int64(grid.columns))
                dict["rows"] = .int(Int64(grid.rows))
                dict["cell_width_px"] = .int(Int64(grid.cellWidthPx))
                dict["cell_height_px"] = .int(Int64(grid.cellHeightPx))
                if let width = grid.cellWidthPoints {
                    dict["cell_width_points"] = .double(width)
                }
                if let height = grid.cellHeightPoints {
                    dict["cell_height_points"] = .double(height)
                }
            }
            if let dockScope = pane.dockScopeRawValue {
                dict["dock_scope"] = .string(dockScope)
            }
            return .object(dict)
        }

        return .ok(.object([
            "workspace_id": .string(snapshot.workspaceID.uuidString),
            "workspace_ref": workspaceRef,
            "panes": .array(panes),
            "window_id": orNull(snapshot.windowID?.uuidString),
            "window_ref": windowRef,
            "container_frame": .object([
                "width": .double(snapshot.containerWidth),
                "height": .double(snapshot.containerHeight),
            ]),
        ]))
    }

    // MARK: - focus

    /// `pane.focus` — focus a pane in the resolved workspace.
    func paneFocus(_ params: [String: JSONValue]) -> ControlCallResult {
        let routing = routingSelectors(params)
        guard context?.controlPaneRoutingResolvesTabManager(routing: routing) ?? false else {
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        }
        guard let paneID = uuid(params, "pane_id") else {
            return .err(code: "invalid_params", message: "Missing or invalid pane_id", data: nil)
        }
        let resolution = context?.controlPaneFocus(routing: routing, paneID: paneID)
            ?? .tabManagerUnavailable
        switch resolution {
        case .tabManagerUnavailable:
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        case .workspaceNotFound:
            return .err(code: "not_found", message: "Workspace not found", data: nil)
        case .paneNotFound(let id):
            return .err(
                code: "not_found",
                message: "Pane not found",
                data: .object(["pane_id": .string(id.uuidString)])
            )
        case .dockUnavailable(let message):
            return .err(
                code: "unavailable",
                message: message,
                data: .object(["pane_id": .string(paneID.uuidString)])
            )
        case .focused(let windowID, let workspaceID, let focusedPaneID):
            return .ok(.object([
                "window_id": orNull(windowID?.uuidString),
                "window_ref": ref(.window, windowID),
                "workspace_id": .string(workspaceID.uuidString),
                "workspace_ref": ref(.workspace, workspaceID),
                "pane_id": .string(focusedPaneID.uuidString),
                "pane_ref": ref(.pane, focusedPaneID),
            ]))
        }
    }

    // MARK: - surfaces

    /// The `pane.surfaces` hop outcome (refs minted in the payload's literal
    /// order: per-row surface refs, then workspace, pane, window).
    private enum PaneSurfacesHopOutcome: Sendable {
        case tabManagerUnavailable
        case paneOrWorkspaceNotFound
        case resolved(
            snapshot: ControlPaneSurfacesSnapshot,
            surfaceRefs: [JSONValue],
            workspaceRef: JSONValue,
            paneRef: JSONValue,
            windowRef: JSONValue
        )
    }

    /// `pane.surfaces` — the surfaces in one pane.
    /// Worker-lane resolution read; see ``paneList(_:context:)``. The
    /// `pane_id` param resolves through the handle registry, so its parse
    /// stays inside the hop too.
    nonisolated func paneSurfaces(
        _ params: [String: JSONValue],
        context: (any ControlCommandContext)?
    ) -> ControlCallResult {
        guard let context else {
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        }
        let outcome: PaneSurfacesHopOutcome = context.controlResolveOnMain { seam in
            let routing = self.routingSelectors(params)
            guard seam.controlPaneRoutingResolvesTabManager(routing: routing) else {
                return .tabManagerUnavailable
            }
            guard let snapshot = seam.controlPaneSurfaces(
                routing: routing,
                paneID: self.uuid(params, "pane_id")
            ) else {
                return .paneOrWorkspaceNotFound
            }
            return .resolved(
                snapshot: snapshot,
                surfaceRefs: snapshot.surfaces.map { self.ref(.surface, $0.surfaceID) },
                workspaceRef: self.ref(.workspace, snapshot.workspaceID),
                paneRef: self.ref(.pane, snapshot.paneID),
                windowRef: self.ref(.window, snapshot.windowID)
            )
        }
        switch outcome {
        case .tabManagerUnavailable:
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        case .paneOrWorkspaceNotFound:
            return .err(code: "not_found", message: "Pane or workspace not found", data: nil)
        case let .resolved(snapshot, surfaceRefs, workspaceRef, paneRef, windowRef):
            let surfaces: [JSONValue] = snapshot.surfaces.enumerated().map { index, surface in
                var item: [String: JSONValue] = [
                    "id": orNull(surface.surfaceID?.uuidString),
                    "ref": surfaceRefs[index],
                    "index": .int(Int64(index)),
                    "title": .string(surface.title),
                    "type": orNull(surface.typeRawValue),
                    "selected": .bool(surface.isSelected),
                ]
                if let dockScope = surface.dockScopeRawValue {
                    item["dock_scope"] = .string(dockScope)
                }
                return .object(item)
            }

            var payload: [String: JSONValue] = [
                "workspace_id": .string(snapshot.workspaceID.uuidString),
                "workspace_ref": workspaceRef,
                "pane_id": .string(snapshot.paneID.uuidString),
                "pane_ref": paneRef,
                "surfaces": .array(surfaces),
                "window_id": orNull(snapshot.windowID?.uuidString),
                "window_ref": windowRef,
            ]
            if let dockScope = snapshot.dockScopeRawValue {
                payload["dock_scope"] = .string(dockScope)
            }
            return .ok(.object(payload))
        }
    }

    // MARK: - create

    // MARK: - swap

    // MARK: - break

    /// `pane.break` — detach a surface into a new workspace.
    func paneBreak(_ params: [String: JSONValue]) -> ControlCallResult {
        let routing = routingSelectors(params)
        guard let context, context.controlPaneRoutingResolvesTabManager(routing: routing) else {
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        }
        let surfaceID = uuid(params, "surface_id")
        if params["surface_id"] != nil, surfaceID == nil {
            return .err(code: "not_found", message: context.controlPaneSurfaceNotFoundMessage(), data: nil)
        }
        let resolution = context.controlPaneBreak(
            routing: routing,
            paneID: uuid(params, "pane_id"),
            surfaceID: surfaceID,
            requestedFocus: bool(params, "focus") ?? false
        )
        switch resolution {
        case .tabManagerUnavailable:
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        case .workspaceNotFound:
            return .err(code: "not_found", message: "Workspace not found", data: nil)
        case .noSourceSurface:
            return .err(code: "not_found", message: "No source surface to break", data: nil)
        case .surfaceNotFound(let id):
            return .err(code: "not_found", message: context.controlPaneSurfaceNotFoundMessage(), data: .object(["surface_id": .string(id.uuidString)]))
        case .detachFailed:
            return .err(code: "internal_error", message: "Failed to detach source surface", data: nil)
        case .createWorkspaceFailed:
            return .err(code: "internal_error", message: "Failed to create workspace for detached surface", data: nil)
        case .destinationPaneUnresolved(let workspaceID, let surfaceID):
            return .err(
                code: "internal_error",
                message: "Failed to resolve destination pane for detached surface",
                data: .object([
                    "workspace_id": .string(workspaceID.uuidString),
                    "surface_id": .string(surfaceID.uuidString),
                ])
            )
        case .broken(let windowID, let workspaceID, let paneID, let surfaceID):
            return .ok(.object([
                "window_id": orNull(windowID?.uuidString),
                "window_ref": ref(.window, windowID),
                "workspace_id": .string(workspaceID.uuidString),
                "workspace_ref": ref(.workspace, workspaceID),
                "pane_id": .string(paneID.uuidString),
                "pane_ref": ref(.pane, paneID),
                "surface_id": .string(surfaceID.uuidString),
                "surface_ref": ref(.surface, surfaceID),
            ]))
        }
    }

    // MARK: - join

    /// `pane.join` — move a surface into a target pane (via surface-move logic).
    func paneJoin(_ params: [String: JSONValue]) -> ControlCallResult {
        guard let targetPaneID = uuid(params, "target_pane_id") else {
            return .err(code: "invalid_params", message: "Missing or invalid target_pane_id", data: nil)
        }
        guard let context else {
            return .err(code: "unavailable", message: "TabManager not available", data: nil)
        }
        let surfaceID = uuid(params, "surface_id")
        if params["surface_id"] != nil, surfaceID == nil {
            return .err(code: "not_found", message: context.controlPaneSurfaceNotFoundMessage(), data: nil)
        }
        let hasFocusParam = bool(params, "focus") != nil
        let resolution = context.controlPaneJoin(
            targetPaneID: targetPaneID,
            surfaceID: surfaceID,
            sourcePaneID: uuid(params, "pane_id"),
            hasFocusParam: hasFocusParam,
            focus: bool(params, "focus") ?? false
        )
        switch resolution {
        case .sourceSurfaceUnresolved(let sourcePaneID):
            return .err(
                code: "not_found",
                message: "Unable to resolve selected surface in source pane",
                data: .object(["pane_id": .string(sourcePaneID.uuidString)])
            )
        case .missingSurface:
            return .err(code: "invalid_params", message: "Missing surface_id (or pane_id with selected surface)", data: nil)
        case .moved(let result):
            return result
        }
    }

    // MARK: - last
}
