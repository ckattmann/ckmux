import CmuxSurfaceCatalogModel
import Foundation

extension SurfaceCatalog {
    /// Metadata updates never advance this revision. Only projection membership
    /// and coordinates can change a guest opener's routing/subscription scope.
    func noteProjectionChanges(from previous: Set<SurfaceProjection>) {
        let changed = projections.symmetricDifference(previous)
        for workspaceID in Set(changed.map(\.workspaceID)) {
            let machines = Set(projections.filter { $0.workspaceID == workspaceID }.map { $0.resource.machine })
            if machines.isEmpty { projectionMachinesByWorkspace.removeValue(forKey: workspaceID) } else { projectionMachinesByWorkspace[workspaceID] = machines }
        }
        for machine in Set(changed.map { $0.resource.machine }) {
            projectionVersions[machine, default: 0] &+= 1
        }
    }

}
