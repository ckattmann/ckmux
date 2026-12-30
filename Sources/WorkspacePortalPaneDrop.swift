import Bonsplit
import Foundation
import CmuxWorkspaces

extension Workspace {
    @discardableResult
    func performPortalSurfaceDrop(
        tabId: UUID,
        sourcePaneId: UUID,
        targetPane paneId: PaneID,
        zone: DropZone
    ) -> Bool {
        let transfer = PaneDragTransfer(
            tabId: tabId, sourcePaneId: sourcePaneId,
            sourceProcessId: Int32(ProcessInfo.processInfo.processIdentifier)
        )
        guard canPerformPortalSurfaceDrop(transfer) else { return false }
        let sourcePane = PaneID(id: sourcePaneId)
        if zone == .center, sourcePane == paneId {
            return true
        }

        return handleExternalTabDrop(BonsplitController.ExternalTabDropRequest(
            tabId: TabID(uuid: tabId),
            sourcePaneId: sourcePane,
            destination: PaneDropRouting.destination(
                targetPane: paneId,
                zone: zone
            )
        ))
    }
}
