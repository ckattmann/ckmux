import Bonsplit
import Foundation

extension Workspace {
    /// Opens or repositions one tool at the actual drop location.
    func handleRightSidebarToolDrop(
        mode: RightSidebarMode,
        destination: BonsplitController.ExternalTabDropRequest.Destination
    ) -> Bool {
        guard !isRetiredFromOwningTabManager, mode.canOpenAsPane, mode.isAvailable() else { return false }
        let target: PaneID
        switch destination {
        case .insert(let pane, _), .split(let pane, _, _): target = pane
        }
        guard bonsplitController.allPaneIds.contains(target) else { return false }
        let existing = panels.values.compactMap { $0 as? RightSidebarToolPanel }.first { $0.mode == mode }
        guard let panel = existing ?? newRightSidebarToolSurface(inPane: target, mode: mode, focus: false),
              let tab = surfaceIdFromPanelId(panel.id) else { return false }
        let index: Int?
        switch destination {
        case .insert(_, let targetIndex): index = targetIndex
        case .split: index = nil
        }
        guard bonsplitController.moveTab(tab, toPane: target, atIndex: index) else {
            if existing == nil { _ = bonsplitController.closeTab(tab) }
            return false
        }
        focusPanel(panel.id)
        return true
    }
}
