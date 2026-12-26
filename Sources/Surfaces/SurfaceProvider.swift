import CmuxSurfaceCatalogModel
import Foundation

/// A provider owns the resources of one machine and knows how to put one on screen.
/// Providers push resource changes into the catalog (`catalog.replaceResources`) and the
/// catalog asks them to materialize a projection. They never track projections themselves.
@MainActor
protocol SurfaceProvider: AnyObject {
    var machine: SurfaceMachineID { get }
    var info: SurfaceMachineInfo { get }
    /// Re-sync from the source of truth (machine list, link snapshot, local panels).
    func refresh() async
    /// Re-sync this provider, optionally bypassing provider-side caches. The
    /// default preserves the legacy provider contract; cloud providers use the
    /// force bit for an explicit `--refresh` request.
    func refresh(force: Bool) async
    /// Create the pane that shows `resource` at `destination` and return the panel it created
    /// (or reused). The catalog records the projection.
    func materialize(_ resource: SurfaceResource, at destination: SurfaceDestination, focus: Bool) async throws -> SurfaceProjection
    /// Same operation with an exact remote placement. A terminal can appear in several
    /// daemon tabs, so callers that came from a workspace pointer pass that tab here.
    func materialize(_ resource: SurfaceResource, remoteView: SurfaceRemoteView?, at destination: SurfaceDestination, focus: Bool) async throws -> SurfaceProjection
    /// Same operation into a pane the workspace already reserved for this resource
    /// (optimistic creation). A provider that cannot adopt materializes a fresh pane;
    /// the caller then closes the reservation when the returned panel differs.
    func materialize(_ resource: SurfaceResource, remoteView: SurfaceRemoteView?, at destination: SurfaceDestination, focus: Bool, adopting reservation: CloudTerminalPaneReservation?) async throws -> SurfaceProjection
    /// Create a new terminal on this machine (remote providers create it in the cmux-tui
    /// session; the local provider spawns a shell) and return its resource.
    func createTerminal(command: [String]?, cwd: String?, name: String?, remoteWorkspaceID: String?) async throws -> SurfaceResource
    /// Called after a restore recorded projections of resources this provider has
    /// already published. Their panes are placeholders until the provider
    /// materializes them, and no later publish is guaranteed to follow.
    func projectionsRestored()
    /// Rebind only projections that became resolvable during the latest publication.
    /// The default keeps providers that do not maintain a targeted reprojection path compatible.
    /// Rebinds only the restored resources that became available in a publication.
    func projectionsRestored(resources: Set<SurfaceResourceID>)
    /// Close a projection's pane: a materialization that lost a race with an existing
    /// projection, or a URL-backed pane whose machine was unregistered. The default
    /// implementation handles providers that use the shared pane factory; providers may
    /// also clear provider-specific bookkeeping. Return true when the provider preserved
    /// the projection, as the local provider does for a moved pane.
    @discardableResult
    func discardMaterialization(_ projection: SurfaceProjection) -> Bool
}

extension SurfaceProvider {
    func createTerminal(command: [String]?, cwd: String?, name: String?, remoteWorkspaceID: String?) async throws -> SurfaceResource {
        try await createTerminal(command: command, cwd: cwd, name: name, remoteWorkspaceID: remoteWorkspaceID)
    }

    func refresh(force: Bool) async {
        await refresh()
    }

    func projectionsRestored() {}

    func projectionsRestored(resources: Set<SurfaceResourceID>) { projectionsRestored() }

    func materialize(_ resource: SurfaceResource, remoteView: SurfaceRemoteView?, at destination: SurfaceDestination, focus: Bool) async throws -> SurfaceProjection {
        try await materialize(resource, at: destination, focus: focus)
    }

    func materialize(_ resource: SurfaceResource, remoteView: SurfaceRemoteView?, at destination: SurfaceDestination, focus: Bool, adopting reservation: CloudTerminalPaneReservation?) async throws -> SurfaceProjection {
        try await materialize(resource, remoteView: remoteView, at: destination, focus: focus)
    }

    @discardableResult
    func discardMaterialization(_ projection: SurfaceProjection) -> Bool {
        SurfacePaneFactory.close(panelID: projection.panelID, in: projection.workspaceID)
        return false
    }
}
