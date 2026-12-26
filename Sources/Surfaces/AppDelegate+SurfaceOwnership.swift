import Bonsplit
import CmuxSurfaceCatalogModel
import Foundation

extension AppDelegate {
    /// Resource identity takes precedence over the view used to render it. A
    /// remote display is carried by a browser panel, but is not a portable tab.
    func surfaceResourceKind(for panel: (any Panel)?) -> SurfaceResourceKind? {
        guard let panel else { return nil }
        if let resource = SurfaceCatalog.shared.projectionRecord(forPanel: panel.id)?.resource {
            return resource.kind
        }
        return panel.panelType == .terminal ? .terminal : nil
    }
}
