import CmuxSurfaceCatalogModel
import Foundation

extension SurfaceCatalog {
    var authoritativeSnapshot: SurfaceCatalogSnapshot {
        return SurfaceCatalogSnapshot(
            machines: machines.values.sorted {
                if $0.id.isLocal != $1.id.isLocal { return $0.id.isLocal }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            },
            resources: resources.values.map(resourceForPresentation).sorted { $0.catalogPrecedes($1) },
            projections: projections.sorted { $0.panelID.uuidString < $1.panelID.uuidString }
        )
    }

    var snapshot: SurfaceCatalogSnapshot { authoritativeSnapshot }
}

extension SurfaceCatalog {
    /// Complete export for the local control socket.
    var export: SurfaceCatalogExport {
        SurfaceCatalogExport(catalog: snapshot)
    }
}
