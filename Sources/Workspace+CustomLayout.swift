import AppKit
import Bonsplit
import Foundation

// MARK: - cmux.json custom layout

extension Workspace {

    func applyCustomLayout(_ layout: CmuxLayoutNode, baseCwd: String, setupCommand: String? = nil) {
        guard let rootPaneId = bonsplitController.allPaneIds.first else { return }

        var focusPanelId: UUID?
        var pendingSetup = setupCommand
        populateCustomPane(
            rootPaneId,
            surfaces: Self.customLayoutSurfaces(layout),
            baseCwd: baseCwd,
            focusPanelId: &focusPanelId,
            pendingSetup: &pendingSetup
        )

        if let focusPanelId {
            focusPanel(focusPanelId)
        }
    }

    /// Sends a config-defined workspace `setup` command to the first terminal
    /// panel. Used by workspace actions/commands that define no custom layout.
    func sendConfigSetupCommand(_ command: String) {
        let firstTerminal: TerminalPanel? = focusedTerminalInputTarget()?.panel ?? {
            for paneId in bonsplitController.allPaneIds {
                for tab in bonsplitController.tabs(inPane: paneId) {
                    if let panelId = panelIdFromSurfaceId(tab.id),
                       let terminal = terminalPanel(for: panelId) {
                        return terminal
                    }
                }
            }
            return nil
        }()
        guard let firstTerminal else { return }
        sendInputWhenReady(command + "\n", to: firstTerminal)
    }

    private static func customLayoutSurfaces(_ node: CmuxLayoutNode) -> [CmuxSurfaceDefinition] {
        switch node {
        case .pane(let pane):
            return pane.surfaces
        case .split(let split):
            return split.children.flatMap(customLayoutSurfaces)
        }
    }

    private func populateCustomPane(
        _ paneId: PaneID,
        surfaces: [CmuxSurfaceDefinition],
        baseCwd: String,
        focusPanelId: inout UUID?,
        pendingSetup: inout String?
    ) {
        let existingPanelIds = bonsplitController
            .tabs(inPane: paneId)
            .compactMap { panelIdFromSurfaceId($0.id) }

        guard !surfaces.isEmpty else { return }

        let firstSurface = surfaces[0]
        if let placeholderPanelId = existingPanelIds.first {
            configureExistingSurface(
                panelId: placeholderPanelId,
                inPane: paneId,
                surface: firstSurface,
                baseCwd: baseCwd,
                focusPanelId: &focusPanelId,
                pendingSetup: &pendingSetup
            )
        }

        // The first surface either reuses or replaces the pane's placeholder.
        // Append only the remaining declarative surfaces in config order, then
        // restore the interactive "next to current" policy immediately.
        let interactiveNewTabPosition = bonsplitController.configuration.newTabPosition
        bonsplitController.configuration.newTabPosition = .end
        defer { bonsplitController.configuration.newTabPosition = interactiveNewTabPosition }

        for surfaceIndex in 1..<surfaces.count {
            createNewSurface(
                inPane: paneId,
                surface: surfaces[surfaceIndex],
                baseCwd: baseCwd,
                focusPanelId: &focusPanelId,
                pendingSetup: &pendingSetup
            )
        }
    }

    /// Consumes the workspace-level setup command on the first terminal surface it
    /// reaches, sequencing it ahead of that surface's own `command`.
    private static func dequeueInitialTerminalInput(
        pendingSetup: inout String?,
        command: String?
    ) -> String? {
        var lines: [String] = []
        if let setup = pendingSetup {
            lines.append(setup)
            pendingSetup = nil
        }
        if let command {
            lines.append(command)
        }
        guard !lines.isEmpty else { return nil }
        return lines.map { $0 + "\n" }.joined()
    }

    private func configureExistingSurface(
        panelId: UUID,
        inPane paneId: PaneID,
        surface: CmuxSurfaceDefinition,
        baseCwd: String,
        focusPanelId: inout UUID?,
        pendingSetup: inout String?
    ) {
        switch surface.type {
        case .terminal where surface.cwd != nil || surface.env != nil:
            // Placeholder can't change cwd/env — replace it
            let resolvedCwd = CmuxConfigStore.resolveCwd(surface.cwd, relativeTo: baseCwd)
            if let panel = newTerminalSurface(
                inPane: paneId,
                focus: false,
                workingDirectory: resolvedCwd,
                startupEnvironment: surface.env ?? [:]
            ) {
                _ = closePanel(panelId, force: true)
                if let name = surface.name { setPanelCustomTitle(panelId: panel.id, title: name) }
                if surface.focus == true { focusPanelId = panel.id }
                if let input = Self.dequeueInitialTerminalInput(pendingSetup: &pendingSetup, command: surface.command) {
                    sendInputWhenReady(input, to: panel)
                }
            }

        case .terminal:
            if let name = surface.name { setPanelCustomTitle(panelId: panelId, title: name) }
            if surface.focus == true { focusPanelId = panelId }
            if let input = Self.dequeueInitialTerminalInput(pendingSetup: &pendingSetup, command: surface.command),
               let terminal = terminalPanel(for: panelId) {
                sendInputWhenReady(input, to: terminal)
            }

        case .browser:
            let url = surface.url.flatMap { URL(string: $0) }

        case .project:
            if let panel = newProjectSurface(
                inPane: paneId,
                projectPath: CmuxConfigStore.resolveCwd(surface.url ?? surface.cwd, relativeTo: baseCwd),
                focus: false
            ) {
                _ = closePanel(panelId, force: true)
                if let name = surface.name { setPanelCustomTitle(panelId: panel.id, title: name) }
                if surface.focus == true { focusPanelId = panel.id }
            }
        }
    }

    private func createNewSurface(
        inPane paneId: PaneID,
        surface: CmuxSurfaceDefinition,
        baseCwd: String,
        focusPanelId: inout UUID?,
        pendingSetup: inout String?
    ) {
        switch surface.type {
        case .terminal:
            let resolvedCwd = CmuxConfigStore.resolveCwd(surface.cwd, relativeTo: baseCwd)
            if let panel = newTerminalSurface(
                inPane: paneId,
                focus: false,
                workingDirectory: resolvedCwd,
                startupEnvironment: surface.env ?? [:]
            ) {
                if let name = surface.name { setPanelCustomTitle(panelId: panel.id, title: name) }
                if surface.focus == true { focusPanelId = panel.id }
                if let input = Self.dequeueInitialTerminalInput(pendingSetup: &pendingSetup, command: surface.command) {
                    sendInputWhenReady(input, to: panel)
                }
            }

        case .browser:
            let url = surface.url.flatMap { URL(string: $0) }

        case .project:
            if let panel = newProjectSurface(
                inPane: paneId,
                projectPath: CmuxConfigStore.resolveCwd(surface.url ?? surface.cwd, relativeTo: baseCwd),
                focus: false
            ) {
                if let name = surface.name { setPanelCustomTitle(panelId: panel.id, title: name) }
                if surface.focus == true { focusPanelId = panel.id }
            }
        }
    }
}
