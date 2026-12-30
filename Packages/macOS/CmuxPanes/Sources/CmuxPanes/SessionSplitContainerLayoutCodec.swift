public import Bonsplit
public import Foundation

/// Encodes and restores the pane tree shared by workspaces and Docks.
///
/// Panel construction remains with the owning container. This service only
/// translates between Bonsplit's live tree and the Sendable session snapshot,
/// and restores already-created tabs without creating terminal processes.
@MainActor
public struct SessionSplitContainerLayoutCodec {
    /// One restored leaf and its pane-local panel ordering.
    public struct RestoreLeaf {
        /// The live Bonsplit leaf receiving the panels.
        public let paneId: PaneID
        /// Saved panel order, selection and tab presentation.
        public let snapshot: SessionPaneLayoutSnapshot

        /// Creates a restored leaf description.
        init(paneId: PaneID, snapshot: SessionPaneLayoutSnapshot) {
            self.paneId = paneId
            self.snapshot = snapshot
        }
    }

    private let controller: BonsplitController

    /// Creates a codec for one live Bonsplit controller.
    public init(controller: BonsplitController) {
        self.controller = controller
    }

    /// Captures the live pane tree and maps each surface tab to its panel id.
    public func snapshot(panelIdForTabId: (TabID) -> UUID?) -> SessionWorkspaceLayoutSnapshot {
        snapshot(node: controller.treeSnapshot(), panelIdForTabId: panelIdForTabId)
    }

    /// Removes panel ids that are no longer restorable and collapses empty
    /// split branches while preserving the saved divider metadata.
    public func pruned(
        _ node: SessionWorkspaceLayoutSnapshot,
        keeping panelIdsToKeep: Set<UUID>
    ) -> SessionWorkspaceLayoutSnapshot? {
        switch node {
        case .pane(let pane):
            let panelIds = pane.panelIds.filter { panelIdsToKeep.contains($0) }
            guard !panelIds.isEmpty else { return nil }
            return .pane(SessionPaneLayoutSnapshot(
                panelIds: panelIds,
                selectedPanelId: pane.selectedPanelId.flatMap {
                    panelIdsToKeep.contains($0) ? $0 : nil
                } ?? panelIds.first,
                isFullWidthTabMode: pane.isFullWidthTabMode
            ))
        case .split(let split):
            let first = pruned(split.first, keeping: panelIdsToKeep)
            let second = pruned(split.second, keeping: panelIdsToKeep)
            switch (first, second) {
            case (.some(let first), .some(let second)):
                return .split(SessionSplitLayoutSnapshot(
                    orientation: split.orientation,
                    dividerPosition: split.dividerPosition,
                    first: first,
                    second: second
                ))
            case (.some(let first), .none):
                return first
            case (.none, .some(let second)):
                return second
            case (.none, .none):
                return nil
            }
        }
    }

    /// The single live pane paired with every saved panel, in saved order.
    public func restoreLeaves(_ layout: SessionWorkspaceLayoutSnapshot) -> [RestoreLeaf] {
        guard let rootPaneId = controller.allPaneIds.first else { return [] }
        return [RestoreLeaf(paneId: rootPaneId, snapshot: layout.flattenedPane)]
    }

    /// Reorders already-alive tabs to match a saved layout.
    ///
    /// If a newer live tab is absent from the saved snapshot, this method
    /// returns before mutating Bonsplit, preserving the current tab order.
    @discardableResult
    public func restoreExistingLayout(
        _ layout: SessionWorkspaceLayoutSnapshot,
        panelIDMap: [UUID: UUID],
        tabIDForPanelID: (UUID) -> TabID?
    ) -> Bool {
        guard let leaf = restoreLeaves(layout).first else { return false }
        let desiredPanelIDs = leaf.snapshot.panelIds.map { panelIDMap[$0] ?? $0 }
        let desiredTabs = desiredPanelIDs.compactMap(tabIDForPanelID)
        guard desiredTabs.count == desiredPanelIDs.count,
              Set(desiredTabs).count == desiredTabs.count else { return false }
        let liveTabIDs = Set(controller.allPaneIds.flatMap {
            controller.tabs(inPane: $0).map(\.id)
        })
        guard liveTabIDs.isSubset(of: Set(desiredTabs)) else {
            return false
        }
        for (index, tabID) in desiredTabs.enumerated() {
            _ = controller.moveTab(tabID, toPane: leaf.paneId, atIndex: index)
        }
        if let selected = leaf.snapshot.selectedPanelId.flatMap({ panelIDMap[$0] ?? $0 }),
           let tabID = tabIDForPanelID(selected) {
            controller.focusPane(leaf.paneId)
            controller.selectTab(tabID)
        }
        _ = controller.setFullWidthTabMode(
            leaf.snapshot.isFullWidthTabMode == true,
            inPane: leaf.paneId
        )
        return true
    }

    private func snapshot(
        node: ExternalTreeNode,
        panelIdForTabId: (TabID) -> UUID?
    ) -> SessionWorkspaceLayoutSnapshot {
        switch node {
        case .pane(let pane):
            let tabs = pane.tabs.compactMap { tab -> (TabID, UUID)? in
                guard let tabUUID = UUID(uuidString: tab.id) else { return nil }
                let tabId = TabID(uuid: tabUUID)
                guard let panelId = panelIdForTabId(tabId) else { return nil }
                return (tabId, panelId)
            }
            let selectedPanelId = pane.selectedTabId
                .flatMap { UUID(uuidString: $0) }
                .flatMap { panelIdForTabId(TabID(uuid: $0)) }
            return .pane(SessionPaneLayoutSnapshot(
                panelIds: tabs.map(\.1),
                selectedPanelId: selectedPanelId,
                isFullWidthTabMode: UUID(uuidString: pane.id).map {
                    controller.isFullWidthTabMode(inPane: PaneID(id: $0))
                }
            ))
        case .split(let split):
            return .split(SessionSplitLayoutSnapshot(
                orientation: split.orientation.lowercased() == "vertical" ? .vertical : .horizontal,
                dividerPosition: split.dividerPosition,
                first: snapshot(node: split.first, panelIdForTabId: panelIdForTabId),
                second: snapshot(node: split.second, panelIdForTabId: panelIdForTabId)
            ))
        }
    }
}
