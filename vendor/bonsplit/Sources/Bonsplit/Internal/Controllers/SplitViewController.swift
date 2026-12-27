import Foundation
import SwiftUI

/// Central controller managing the entire split view state (internal implementation)
@Observable
@MainActor
final class SplitViewController {
    /// The public wrapper that owns this controller.
    weak var publicController: BonsplitController?

    /// The root pane node
    private(set) var rootNode: SplitNode

    /// Live indexes for host queries.
    @ObservationIgnored private var paneStatesById: [PaneID: PaneState]
    @ObservationIgnored private var paneIdsByTabId: [UUID: PaneID]

    /// Currently focused pane ID.
    var focusedPaneId: PaneID?

    /// The only tab-drag state. SwiftUI observes this for visual feedback and
    /// hit-testing while drop delegates read the same value synchronously.
    var tabDragSession: TabDragSession?

    /// A dropped tab whose drag image is still sliding into its slot: its
    /// item draws nothing there until the image lands (``beginTabSettle(_:)``).
    var settlingTabId: UUID?
    @ObservationIgnored var tabSettleGeneration = 0

    /// Monotonic counter incremented on each drag start. The current value is
    /// copied into ``tabDragSession`` to invalidate stale lifecycle callbacks.
    var dragGeneration: Int = 0

    /// Native sources stay alive independently of SwiftUI tab/view teardown.
    @ObservationIgnored var nativeTabDragSources: [Int: TabDragSessionSource] = [:]

    /// Process-local capability store shared by tab-drag sources and destinations.
    @ObservationIgnored let tabDragTransferRegistry: TabDragTransferRegistry

    /// When false, drop delegates reject all drags and NSViews are hidden.
    /// Mirrors BonsplitController.isInteractive. Must be observable so
    /// updateNSView is called to toggle isHidden on the AppKit containers.
    var isInteractive: Bool = true

    /// When false, pane tab shortcut hints stay hidden even if this pane is
    /// selected. The host app owns this because keyboard focus can move outside
    /// Bonsplit while the selected pane remains unchanged.
    var tabShortcutHintsEnabled: Bool = true

    /// Handler for file/URL drops from external apps (e.g. Finder).
    /// Receives the dropped URLs and the pane ID where the drop occurred.
    @ObservationIgnored var onFileDrop: ((_ urls: [URL], _ paneId: PaneID) -> Bool)?

    /// During drop, SwiftUI may keep the source tab view alive briefly (default removal animation)
    /// even after we've updated the model. Hide it explicitly so it disappears immediately.
    var dragHiddenSourceTabId: UUID?
    var dragHiddenSourcePaneId: PaneID?

    /// Current frame of the entire split view container
    var containerFrame: CGRect = .zero

    /// Callback for geometry changes
    var onGeometryChange: (() -> Void)?

    @ObservationIgnored private var tabBarRenderWindowStart: TimeInterval = 0
    @ObservationIgnored private var tabBarRenderWindowLastRender: TimeInterval = 0
    @ObservationIgnored private var tabBarRenderWindowRenderCount = 0
    @ObservationIgnored private var tabBarRenderWindowTabCount = 0
    @ObservationIgnored private var tabBarRenderWindowPanes: Set<PaneID> = []
    @ObservationIgnored private var tabBarRenderWindowReported = false

    /// Records a tab-bar body evaluation and emits one diagnostic for a sustained
    /// render window. This is intentionally inactive unless the host installs a
    /// diagnostic handler. Hosts that install the handler pay the small counter
    /// cost needed to identify a sustained render storm.
    func recordTabBarRender(
        paneId: PaneID,
        tabCount: Int,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        guard let handler = publicController?.onTabBarRenderDiagnostic else {
            resetTabBarRenderWindow()
            return
        }

        if tabBarRenderWindowStart == 0
            || now - tabBarRenderWindowLastRender > 0.1
            || now - tabBarRenderWindowStart > 2 {
            resetTabBarRenderWindow()
            tabBarRenderWindowStart = now
        }

        tabBarRenderWindowLastRender = now
        tabBarRenderWindowRenderCount += 1
        tabBarRenderWindowTabCount += tabCount
        tabBarRenderWindowPanes.insert(paneId)

        let elapsed = now - tabBarRenderWindowStart
        guard !tabBarRenderWindowReported,
              elapsed >= 0.5,
              tabBarRenderWindowRenderCount >= 32 else {
            return
        }

        tabBarRenderWindowReported = true
        handler(
            TabBarRenderDiagnostic(
                elapsed: elapsed,
                renderCount: tabBarRenderWindowRenderCount,
                tabCount: tabBarRenderWindowTabCount,
                paneCount: tabBarRenderWindowPanes.count
            )
        )
    }

    private func resetTabBarRenderWindow() {
        tabBarRenderWindowStart = 0
        tabBarRenderWindowLastRender = 0
        tabBarRenderWindowRenderCount = 0
        tabBarRenderWindowTabCount = 0
        tabBarRenderWindowPanes.removeAll(keepingCapacity: true)
        tabBarRenderWindowReported = false
    }

    convenience init(rootNode: SplitNode? = nil) {
        self.init(
            rootNode: rootNode,
            tabDragTransferRegistry: TabDragTransferRegistry()
        )
    }

    init(rootNode: SplitNode? = nil, tabDragTransferRegistry: TabDragTransferRegistry) {
        self.tabDragTransferRegistry = tabDragTransferRegistry
        let resolvedRoot: SplitNode
        let initialFocusedPaneId: PaneID?
        if let rootNode {
            resolvedRoot = rootNode
            initialFocusedPaneId = nil
        } else {
            // Initialize with a single pane containing a welcome tab
            let welcomeTab = TabItem(title: "Welcome", icon: "star")
            let initialPane = PaneState(tabs: [welcomeTab])
            resolvedRoot = .pane(initialPane)
            initialFocusedPaneId = initialPane.id
        }

        let indexes = Self.makeIndexes(for: resolvedRoot)
        self.rootNode = resolvedRoot
        self.paneStatesById = indexes.panes
        self.paneIdsByTabId = indexes.tabOwners
        self.focusedPaneId = initialFocusedPaneId
    }

    // MARK: - Indexed State

    func paneState(for paneId: PaneID) -> PaneState? {
        paneStatesById[paneId]
    }

    func paneId(containing tabId: UUID) -> PaneID? {
        paneIdsByTabId[tabId]
    }

    func selectedTabId(inPane paneId: PaneID) -> UUID? {
        paneStatesById[paneId]?.selectedTabId
    }

    var paneCount: Int {
        paneStatesById.count
    }

    private static func makeIndexes(
        for rootNode: SplitNode
    ) -> (panes: [PaneID: PaneState], tabOwners: [UUID: PaneID]) {
        var panes: [PaneID: PaneState] = [:]
        var tabOwners: [UUID: PaneID] = [:]
        var pendingNodes = [rootNode]

        while let node = pendingNodes.popLast() {
            switch node {
            case .pane(let pane):
                panes[pane.id] = pane
                for tab in pane.tabs {
                    tabOwners[tab.id] = pane.id
                }
            }
        }

        return (panes, tabOwners)
    }

    // MARK: - Focus Management

    /// Set focus to a specific pane
    func focusPane(_ paneId: PaneID) {
        guard paneStatesById[paneId] != nil else { return }
#if DEBUG
        dlog("focus.bonsplit pane=\(paneId.id.uuidString.prefix(5))")
#endif
        focusedPaneId = paneId
    }

    /// Get the currently focused pane state
    var focusedPane: PaneState? {
        guard let focusedPaneId else { return nil }
        return paneStatesById[focusedPaneId]
    }

    // MARK: - Tab Operations

    /// Add a tab to the focused pane (or specified pane)
    func addTab(_ tab: TabItem, toPane paneId: PaneID? = nil, atIndex index: Int? = nil) {
        let targetPaneId = paneId ?? focusedPaneId
        guard let targetPaneId,
              let pane = paneStatesById[targetPaneId] else { return }

        if let index {
            pane.insertTab(tab, at: index)
        } else {
            pane.addTab(tab)
        }
        paneIdsByTabId[tab.id] = targetPaneId
    }

    /// Move a tab from one pane to another
    func moveTab(_ tab: TabItem, from sourcePaneId: PaneID, to targetPaneId: PaneID, atIndex index: Int? = nil) {
        guard let sourcePane = paneStatesById[sourcePaneId],
              let targetPane = paneStatesById[targetPaneId] else { return }

        if sourcePaneId == targetPaneId {
            guard let sourceIndex = sourcePane.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
            sourcePane.moveTab(
                from: sourceIndex,
                to: index.map { min(max(0, $0), sourcePane.tabs.count) } ?? sourcePane.tabs.count
            )
            sourcePane.selectTab(tab.id)
            focusPane(sourcePaneId)
            return
        }

        guard removeTab(tab.id, fromPane: sourcePaneId) != nil else { return }

        if let index {
            targetPane.insertTab(tab, at: index)
        } else {
            targetPane.addTab(tab)
        }
        paneIdsByTabId[tab.id] = targetPaneId

        // Focus target pane
        focusPane(targetPaneId)
    }

    /// Remove a tab while keeping its pane in the tree.
    /// Callers that leave an empty pane decide whether to close or refill it.
    @discardableResult
    func removeTab(_ tabId: UUID, fromPane paneId: PaneID) -> TabItem? {
        guard let pane = paneStatesById[paneId],
              let removedTab = pane.removeTab(tabId) else { return nil }
        if paneIdsByTabId[tabId] == paneId {
            paneIdsByTabId.removeValue(forKey: tabId)
        }
        return removedTab
    }

    /// Close a tab in a specific pane
    func closeTab(_ tabId: UUID, inPane paneId: PaneID) {
        removeTab(tabId, fromPane: paneId)
    }

    /// Create a new tab in the focused pane
    func createNewTab() {
        guard let pane = focusedPane else { return }
        let count = pane.tabs.count + 1
        let newTab = TabItem(title: "Untitled \(count)", icon: "doc")
        addTab(newTab, toPane: pane.id)
    }

    /// Close the currently selected tab in the focused pane
    func closeSelectedTab() {
        guard let pane = focusedPane,
              let selectedTabId = pane.selectedTabId else { return }
        closeTab(selectedTabId, inPane: pane.id)
    }

    /// Select the previous tab in the focused pane
    func selectPreviousTab() {
        guard let pane = focusedPane,
              let selectedTabId = pane.selectedTabId,
              let currentIndex = pane.tabs.firstIndex(where: { $0.id == selectedTabId }),
              !pane.tabs.isEmpty else { return }

        let newIndex = currentIndex > 0 ? currentIndex - 1 : pane.tabs.count - 1
        pane.selectTab(pane.tabs[newIndex].id)
    }

    /// Select the next tab in the focused pane
    func selectNextTab() {
        guard let pane = focusedPane,
              let selectedTabId = pane.selectedTabId,
              let currentIndex = pane.tabs.firstIndex(where: { $0.id == selectedTabId }),
              !pane.tabs.isEmpty else { return }

        let newIndex = currentIndex < pane.tabs.count - 1 ? currentIndex + 1 : 0
        pane.selectTab(pane.tabs[newIndex].id)
    }


}
