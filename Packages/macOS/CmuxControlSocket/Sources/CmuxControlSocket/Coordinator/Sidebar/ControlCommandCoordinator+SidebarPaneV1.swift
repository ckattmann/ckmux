internal import Foundation

/// The v1 bonsplit pane commands (`list_panes` / `list_pane_surfaces` /
/// `focus_pane` / `focus_surface_by_panel`) and the misc v1 surface ops (`new_surface` / `close_surface` /
/// `reload_config` / `refresh_surfaces` / `surface_health`), lifted
/// byte-faithfully from the former `TerminalController` bodies.
extension ControlCommandCoordinator {
    // MARK: - Pane listings / focus

    /// `list_panes` — list the selected workspace's panes.
    func sidebarListPanes() -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }
        guard let snapshot = sidebarContext?.controlSidebarPaneList() else {
            return "ERROR: No tab selected"
        }
        let lines = snapshot.paneIDs.enumerated().map { index, paneID in
            let selected = paneID == snapshot.focusedPaneID ? "*" : " "
            let tabCount = snapshot.tabCounts[index]
            return "\(selected) \(index): \(paneID.uuidString) [\(tabCount) tabs]"
        }
        return lines.isEmpty ? "No panes" : lines.joined(separator: "\n")
    }

    /// `list_pane_surfaces` — list one pane's bonsplit tabs.
    func sidebarListPaneSurfaces(_ args: String) -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }

        // Parse --pane=<pane-id|index> argument (UUID preferred).
        var paneArg: String?
        for part in args.split(separator: " ") {
            if part.hasPrefix("--pane=") {
                paneArg = String(part.dropFirst(7))
                break
            }
        }

        switch sidebarContext?.controlSidebarPaneSurfaces(paneArg: paneArg) ?? .noTabSelected {
        case .noTabSelected:
            return "ERROR: No tab selected"
        case .paneNotFound:
            return "ERROR: Pane not found"
        case .noPaneTarget:
            return "ERROR: No pane to list tabs from"
        case .rows(let rows):
            let lines = rows.enumerated().map { index, row in
                let selected = row.isSelected ? "*" : " "
                let panelIdStr = row.panelIDString ?? "unknown"
                return "\(selected) \(index): \(row.title) [panel:\(panelIdStr)]"
            }
            return lines.isEmpty ? "No tabs in pane" : lines.joined(separator: "\n")
        }
    }

    /// `focus_pane` — focus a pane by UUID or index.
    func sidebarFocusPane(_ args: String) -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }
        let paneArg = args.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !paneArg.isEmpty else { return "ERROR: Usage: focus_pane <pane_id>" }

        return sidebarContext?.controlSidebarFocusPane(paneArg: paneArg) ?? false
            ? "OK"
            : "ERROR: Pane not found"
    }

    /// `focus_surface_by_panel` — focus a surface by its panel UUID.
    func sidebarFocusSurfaceByPanel(_ args: String) -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }
        let tabArg = args.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tabArg.isEmpty else { return "ERROR: Usage: focus_surface_by_panel <panel_id>" }

        guard let panelUUID = UUID(uuidString: tabArg),
              sidebarContext?.controlSidebarFocusSurfaceByPanel(panelID: panelUUID) ?? false else {
            return "ERROR: Panel not found"
        }
        return "OK"
    }

    // MARK: - New / close surface

    /// `new_surface` — create a terminal surface in a pane.
    func sidebarNewSurface(_ args: String) -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }

        // Parse arguments: --pane=<pane_id>
        var paneArg: String? = nil

        let parts = args.split(separator: " ")
        for part in parts {
            let partStr = String(part)
            if partStr.hasPrefix("--pane=") {
                paneArg = String(partStr.dropFirst(7))
            }
        }

        switch sidebarContext?.controlSidebarNewSurface(paneArg: paneArg) ?? .noTabSelected {
        case .noTabSelected, .failed:
            return "ERROR: Failed to create tab"
        case .paneNotFound:
            return "ERROR: Pane not found"
        case .created(let id):
            return "OK \(id.uuidString)"
        case .routedToRemote:
            return "OK routed-to-remote-tmux"
        }
    }

    /// `close_surface` — close a surface (focused surface when no argument).
    func sidebarCloseSurface(_ args: String) -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }

        let parts = args.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let force = parts.contains("--force")
        let surfaceParts = parts.filter { $0 != "--force" }
        let trimmed = surfaceParts.joined(separator: " ")
        switch sidebarContext?.controlSidebarCloseSurface(surfaceArg: trimmed.isEmpty ? nil : trimmed, force: force) ?? .noTabSelected {
        case .noTabSelected, .closeFailed:
            return "ERROR: \(sidebarContext?.controlSidebarCloseStrings().failed ?? "Failed to close surface")"
        case .surfaceNotFound:
            return "ERROR: Surface not found"
        case .lastSurface:
            return "ERROR: Cannot close the last surface"
        case .confirmationRequired:
            return "ERROR: \(sidebarContext?.controlSidebarCloseStrings().confirmationRequired ?? "Surface has a running process; retry with --force")"
        case .closed:
            return "OK"
        }
    }

    // MARK: - Misc ops

    /// `reload_config` — reload the Ghostty configuration.
    func sidebarReloadConfig(_ args: String) -> String {
        let trimmed = args.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.isEmpty else {
            return "ERROR: Usage: reload_config"
        }
        sidebarContext?.controlSidebarReloadConfig(completion: {})
        return "OK Reloaded config"
    }

    /// `refresh_surfaces` — force-refresh the selected workspace's terminals.
    func sidebarRefreshSurfaces() -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }
        let refreshedCount = sidebarContext?.controlSidebarRefreshSurfaces() ?? 0
        return "OK Refreshed \(refreshedCount) surfaces"
    }

    /// `surface_health` — per-panel hosting diagnostics.
    func sidebarSurfaceHealth(_ args: String) -> String {
        guard sidebarContext?.controlSidebarTabManagerAvailable() ?? false else {
            return "ERROR: TabManager not available"
        }
        guard let rows = sidebarContext?.controlSidebarSurfaceHealth(tabArg: args) else {
            return "ERROR: Tab not found"
        }
        let lines = rows.enumerated().map { index, row -> String in
            let panelId = row.panelID.uuidString
            let type = row.typeRawValue
            switch row.kind {
            case .terminal(let inWindow, let portalHosted, let viewDepth):
                return "\(index): \(panelId) type=\(type) in_window=\(inWindow) portal=\(portalHosted) view_depth=\(viewDepth)"
            case .other:
                return "\(index): \(panelId) type=\(type) in_window=unknown"
            }
        }
        return lines.isEmpty ? "No surfaces" : lines.joined(separator: "\n")
    }
}
