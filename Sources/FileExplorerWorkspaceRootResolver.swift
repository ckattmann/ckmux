import CmuxSurfaceCatalogModel
import Foundation

/// Both Files presentations resolve through the same workspace and account authority.
@MainActor
struct FileExplorerWorkspaceRootResolver {
    let catalog: SurfaceCatalog

    init(catalog: SurfaceCatalog? = nil) {
        self.catalog = catalog ?? SurfaceCatalog.shared
    }

    func resolve(_ workspace: Workspace) -> FileExplorerWorkspaceRoot {
        let path = workspace.currentDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        // A local workspace may not have reported a cwd yet (fresh and
        // restored workspaces do this briefly).  Files still belongs to this
        // Mac; use its home directory instead of dropping the root entirely.
        let localPath = path.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.path : path
        return .local(workspaceId: workspace.id, path: localPath)
    }

}
