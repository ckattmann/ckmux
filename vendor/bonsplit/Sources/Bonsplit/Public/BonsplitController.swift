import Foundation
import SwiftUI

/// Main controller for the split tab bar system
@MainActor
@Observable
public final class BonsplitController {

    public struct ExternalTabDropRequest {
        public enum Destination {
            case insert(targetPane: PaneID, targetIndex: Int?)
        }

        public let tabId: TabID
        public let sourcePaneId: PaneID
        public let destination: Destination

        public init(tabId: TabID, sourcePaneId: PaneID, destination: Destination) {
            self.tabId = tabId
            self.sourcePaneId = sourcePaneId
            self.destination = destination
        }
    }

    public struct ExternalFileDropRequest {
        public let urls: [URL]
        public let destination: ExternalTabDropRequest.Destination

        public init(urls: [URL], destination: ExternalTabDropRequest.Destination) {
            self.urls = urls
            self.destination = destination
        }
    }

    // MARK: - Delegate

    /// Delegate for receiving callbacks about tab bar events
    public weak var delegate: BonsplitDelegate?

    // MARK: - Configuration

    /// Configuration for behavior and appearance
    public var configuration: BonsplitConfiguration

    /// When false, drop delegates reject all drags. Set to false for inactive workspaces
    /// so their views (kept alive in a ZStack for state preservation) don't intercept drags
    /// meant for the active workspace.
    @ObservationIgnored public var isInteractive: Bool = true {
        didSet { internalController.isInteractive = isInteractive }
    }

    /// Whether pane tab shortcut hints are currently actionable.
    ///
    /// Pane focus is internal to Bonsplit, but host apps can move keyboard focus
    /// to external controls while keeping the focused pane selected. Set this
    /// to false when pane-number shortcuts should not currently be advertised.
    public var tabShortcutHintsEnabled: Bool = true {
        didSet { internalController.tabShortcutHintsEnabled = tabShortcutHintsEnabled }
    }

    /// Handler for file/URL drops from external apps (e.g., Finder).
    /// Called when files are dropped onto a pane's content area.
    /// Return `true` if the drop was handled.
    @ObservationIgnored public var onFileDrop: ((_ urls: [URL], _ paneId: PaneID) -> Bool)? {
        didSet { internalController.onFileDrop = onFileDrop }
    }

    /// Handler for tab drops originating from another Bonsplit controller (e.g. another workspace/window).
    /// Return `true` when the drop has been handled by the host application.
    @ObservationIgnored public var onExternalTabDrop: ((ExternalTabDropRequest) -> Bool)?

    /// Handler for file drops from external apps, routed through pane drop zones.
    /// Return `true` when the drop has been handled by the host application.
    @ObservationIgnored public var onExternalFileDrop: ((ExternalFileDropRequest) -> Bool)?

    /// Host-provided destinations for the tab context menu's Move Tab submenu.
    @ObservationIgnored public var tabContextMoveDestinationsProvider: ((TabID, PaneID) -> [TabContextMoveDestination])?

    /// Host-provided state evaluated when the tab context menu opens. Refreshing actions
    /// remain visible but disabled; hidden actions are omitted.
    @ObservationIgnored public var tabContextForkConversationAvailabilityProvider: ((TabID, PaneID) -> TabContextForkConversationAvailability)?

    /// Host-provided refresh invoked when Fork Conversation availability is still loading
    /// as the tab context menu opens. When it returns, the open menu re-evaluates the
    /// synchronous availability provider and updates its items in place.
    @ObservationIgnored public var tabContextForkConversationAvailabilityRefreshHandler: (@MainActor (TabID, PaneID) async -> Void)?

    /// Host-provided default destination for the tab context menu's primary "Fork
    /// Conversation" action. Return a destination-specific fork action; invalid values
    /// fall back to `.forkConversationNewTab`.
    @ObservationIgnored public var tabContextForkConversationDefaultActionProvider: ((TabID, PaneID) -> TabContextAction)?

    /// Host-provided synchronous check that decides whether the tab context menu should
    /// surface a "Disconnect SSH" action for the tab (e.g. a terminal surface attached to
    /// a host-managed remote connection). Return `true` to show the item, `false` (or omit
    /// the provider) to hide it.
    @ObservationIgnored public var tabContextDisconnectRemoteAvailabilityProvider: ((TabID, PaneID) -> Bool)?

    /// Called when the user explicitly requests to close a tab from the tab strip UI.
    /// Internal host-driven closes should not use this hook.
    @ObservationIgnored public var onTabCloseRequest: ((_ tabId: TabID, _ paneId: PaneID, _ source: TabCloseRequestSource) -> Void)?

    /// Host-provided middle-click capture overlay for tab items. AppKit hosts
    /// can supply their shared capture view here without making Bonsplit depend
    /// on the host UI package.
    @ObservationIgnored public var tabMiddleClickCapture: ((@escaping () -> Void) -> AnyView)?

    /// Called once when tab-bar body evaluation remains active across a sustained
    /// render window. Hosts can use this low-volume signal to diagnose main-thread
    /// render storms without adding work to ordinary tab-bar updates.
    @ObservationIgnored public var onTabBarRenderDiagnostic: (@MainActor (TabBarRenderDiagnostic) -> Void)?

    /// Called when the user explicitly requests to toggle full-width-tab mode from tab chrome.
    /// When set, the host owns the full toggle and should return whether it succeeded.
    @ObservationIgnored public var onTabFullWidthToggleRequest: (@MainActor (_ tabId: TabID, _ paneId: PaneID) -> Bool)?

    // MARK: - Internal State

    internal var internalController: SplitViewController

    // MARK: - Initialization

    /// Creates an isolated controller with the specified configuration.
    ///
    /// Use ``init(configuration:tabDragTransferRegistry:)`` when multiple
    /// controllers may exchange tabs.
    ///
    /// - Parameter configuration: The controller's behavior and appearance.
    public init(configuration: BonsplitConfiguration = .default) {
        self.configuration = configuration
        self.internalController = SplitViewController()
        configureInternalController()
    }

    /// Creates a controller with explicit ownership of its tab-drag capabilities.
    ///
    /// Controllers that exchange tabs must receive the same registry. Controllers
    /// created without one are isolated, which keeps independent hosts and tests
    /// from sharing hidden process state.
    ///
    /// - Parameters:
    ///   - configuration: The controller's behavior and appearance.
    ///   - tabDragTransferRegistry: The capability registry shared by controllers
    ///     that may exchange tabs.
    public init(
        configuration: BonsplitConfiguration,
        tabDragTransferRegistry: TabDragTransferRegistry
    ) {
        self.configuration = configuration
        self.internalController = SplitViewController(
            tabDragTransferRegistry: tabDragTransferRegistry
        )
        configureInternalController()
    }

    private func configureInternalController() {
        internalController.publicController = self
    }

    // MARK: - Tab Operations

    /// Create a new tab in the focused pane (or specified pane)
    /// - Parameters:
    ///   - title: The tab title
    ///   - icon: Optional SF Symbol name for the tab icon
    ///   - iconImageData: Optional image data (PNG recommended) for the tab icon. When present, takes precedence over `icon`.
    ///   - iconAsset: Optional asset-catalog image name for the tab icon. Resolved in the host app bundle.
    ///   - kind: Consumer-defined tab kind identifier (e.g. "terminal", "browser")
    ///   - hasCustomTitle: Whether the tab title came from a custom user override
    ///   - isDirty: Whether the tab shows a dirty indicator
    ///   - showsNotificationBadge: Whether the tab shows an "unread/activity" badge
    ///   - isLoading: Whether the tab shows an activity/loading indicator (e.g. spinning icon)
    ///   - isAudioMuted: Whether the tab shows browser audio as muted
    ///   - isPinned: Whether the tab should be treated as pinned
    ///   - pane: Optional pane to add the tab to (defaults to focused pane)
    /// - Returns: The TabID of the created tab, or nil if creation was vetoed by delegate
    @discardableResult
    public func createTab(
        title: String,
        hasCustomTitle: Bool = false,
        icon: String? = "doc.text",
        iconImageData: Data? = nil,
        iconAsset: String? = nil,
        kind: String? = nil,
        isDirty: Bool = false,
        showsNotificationBadge: Bool = false,
        isLoading: Bool = false,
        isAudioMuted: Bool = false,
        isAudioPlaying: Bool = false,
        isPinned: Bool = false,
        showsRemoteIndicator: Bool = false,
        inPane pane: PaneID? = nil
    ) -> TabID? {
        let tabId = TabID()
        let tab = Tab(
            id: tabId,
            title: title,
            hasCustomTitle: hasCustomTitle,
            icon: icon,
            iconImageData: iconImageData,
            iconAsset: iconAsset,
            kind: kind,
            isDirty: isDirty,
            showsNotificationBadge: showsNotificationBadge,
            isLoading: isLoading,
            isAudioMuted: isAudioMuted,
            isAudioPlaying: isAudioPlaying,
            isPinned: isPinned,
            showsRemoteIndicator: showsRemoteIndicator
        )
        let targetPane = pane ?? focusedPaneId ?? PaneID(id: internalController.rootNode.allPaneIds.first!.id)

        // Check with delegate
        if delegate?.splitTabBar(self, shouldCreateTab: tab, inPane: targetPane) == false {
            return nil
        }

        // Calculate insertion index based on configuration
        let insertIndex: Int?
        switch configuration.newTabPosition {
        case .current:
            // Insert after the currently selected tab
            if let paneState = internalController.paneState(for: targetPane),
               let selectedTabId = paneState.selectedTabId,
               let currentIndex = paneState.tabs.firstIndex(where: { $0.id == selectedTabId }) {
                insertIndex = currentIndex + 1
            } else {
                // No selected tab, append to end
                insertIndex = nil
            }
        case .end:
            insertIndex = nil
        }

        // Create internal TabItem
        let tabItem = TabItem(
            id: tabId.id,
            title: title,
            hasCustomTitle: hasCustomTitle,
            icon: icon,
            iconImageData: iconImageData,
            iconAsset: iconAsset,
            kind: kind,
            isDirty: isDirty,
            showsNotificationBadge: showsNotificationBadge,
            isLoading: isLoading,
            isAudioMuted: isAudioMuted,
            isAudioPlaying: isAudioPlaying,
            isPinned: isPinned,
            showsRemoteIndicator: showsRemoteIndicator
        )
        internalController.addTab(tabItem, toPane: PaneID(id: targetPane.id), atIndex: insertIndex)

        // Notify delegate
        delegate?.splitTabBar(self, didCreateTab: tab, inPane: targetPane)

        return tabId
    }

    /// Request the delegate to create a new tab of the given kind in a pane.
    /// The delegate is responsible for the actual creation logic.
    public func requestNewTab(kind: String, inPane pane: PaneID) {
        delegate?.splitTabBar(self, didRequestNewTab: kind, inPane: pane)
    }

    /// Request the delegate to handle a host-defined tab bar action.
    public func requestCustomAction(_ identifier: String, inPane pane: PaneID) {
        delegate?.splitTabBar(self, didRequestCustomAction: identifier, inPane: pane)
    }

    /// Request the delegate to handle a tab context-menu action.
    public func requestTabContextAction(_ action: TabContextAction, for tabId: TabID, inPane pane: PaneID) {
        if action == .toggleFullWidthTab {
            _ = requestTabFullWidthToggle(for: tabId, inPane: pane)
            return
        }

        guard let tab = tab(tabId) else { return }
        delegate?.splitTabBar(self, didRequestTabContextAction: action, for: tab, inPane: pane)
    }

    /// Request the delegate to move a tab to a host-provided destination.
    public func requestTabMove(toDestination destinationId: String, for tabId: TabID, inPane pane: PaneID) {
        guard let tab = tab(tabId) else { return }
        delegate?.splitTabBar(self, didRequestTabMoveToDestination: destinationId, for: tab, inPane: pane)
    }

    /// Update an existing tab's metadata
    /// - Parameters:
    ///   - tabId: The tab to update
    ///   - title: New title (pass nil to keep current)
    ///   - icon: New icon (pass nil to keep current, pass .some(nil) to remove icon)
    ///   - iconImageData: New icon image data (pass nil to keep current, pass .some(nil) to remove)
    ///   - iconAsset: New asset-catalog icon name (pass nil to keep current, pass .some(nil) to remove)
    ///   - kind: New tab kind (pass nil to keep current, pass .some(nil) to clear)
    ///   - hasCustomTitle: New custom-title state (pass nil to keep current)
    ///   - isDirty: New dirty state (pass nil to keep current)
    ///   - showsNotificationBadge: New badge state (pass nil to keep current)
    ///   - isLoading: New loading/busy state (pass nil to keep current)
    ///   - isAudioMuted: New browser-audio mute state (pass nil to keep current)
    ///   - isAudioPlaying: New audible-audio state (pass nil to keep current)
    ///   - isPinned: New pinned state (pass nil to keep current)
    ///   - presence: New shared-terminal presence (pass nil to keep current, pass .some(nil) to remove)
    public func updateTab(
        _ tabId: TabID,
        title: String? = nil,
        icon: String?? = nil,
        iconImageData: Data?? = nil,
        iconAsset: String?? = nil,
        kind: String?? = nil,
        hasCustomTitle: Bool? = nil,
        isDirty: Bool? = nil,
        showsNotificationBadge: Bool? = nil,
        isLoading: Bool? = nil,
        isAudioMuted: Bool? = nil,
        isAudioPlaying: Bool? = nil,
        isPinned: Bool? = nil,
        showsRemoteIndicator: Bool? = nil,
        presence: TabPresence?? = nil,
        status: TabStatus?? = nil
    ) {
        guard let (pane, tabIndex) = findTabInternal(tabId) else { return }
        let currentTab = pane.tabs[tabIndex]
        let didChange =
            title.map { currentTab.title != $0 } ?? false ||
            icon.map { currentTab.icon != $0 } ?? false ||
            iconImageData.map { currentTab.iconImageData != $0 } ?? false ||
            iconAsset.map { currentTab.iconAsset != $0 } ?? false ||
            kind.map { currentTab.kind != $0 } ?? false ||
            hasCustomTitle.map { currentTab.hasCustomTitle != $0 } ?? false ||
            isDirty.map { currentTab.isDirty != $0 } ?? false ||
            showsNotificationBadge.map { currentTab.showsNotificationBadge != $0 } ?? false ||
            isLoading.map { currentTab.isLoading != $0 } ?? false ||
            isAudioMuted.map { currentTab.isAudioMuted != $0 } ?? false ||
            isAudioPlaying.map { currentTab.isAudioPlaying != $0 } ?? false ||
            isPinned.map { currentTab.isPinned != $0 } ?? false ||
            showsRemoteIndicator.map { currentTab.showsRemoteIndicator != $0 } ?? false ||
            presence.map { currentTab.presence != $0 } ?? false ||
            status.map { currentTab.status != $0 } ?? false
        guard didChange else { return }

        if let title, currentTab.title != title { currentTab.title = title }
        if let icon, currentTab.icon != icon { currentTab.icon = icon }
        if let iconImageData, currentTab.iconImageData != iconImageData {
            currentTab.iconImageData = iconImageData
        }
        if let iconAsset, currentTab.iconAsset != iconAsset { currentTab.iconAsset = iconAsset }
        if let kind, currentTab.kind != kind { currentTab.kind = kind }
        if let hasCustomTitle, currentTab.hasCustomTitle != hasCustomTitle {
            currentTab.hasCustomTitle = hasCustomTitle
        }
        if let isDirty, currentTab.isDirty != isDirty { currentTab.isDirty = isDirty }
        if let showsNotificationBadge,
           currentTab.showsNotificationBadge != showsNotificationBadge {
            currentTab.showsNotificationBadge = showsNotificationBadge
        }
        if let isLoading, currentTab.isLoading != isLoading { currentTab.isLoading = isLoading }
        if let isAudioMuted, currentTab.isAudioMuted != isAudioMuted {
            currentTab.isAudioMuted = isAudioMuted
        }
        if let isAudioPlaying, currentTab.isAudioPlaying != isAudioPlaying {
            currentTab.isAudioPlaying = isAudioPlaying
        }
        if let isPinned, currentTab.isPinned != isPinned { currentTab.isPinned = isPinned }
        if let showsRemoteIndicator,
           currentTab.showsRemoteIndicator != showsRemoteIndicator {
            currentTab.showsRemoteIndicator = showsRemoteIndicator
        }
        if let presence, currentTab.presence != presence { currentTab.presence = presence }
        if let status, currentTab.status != status { currentTab.status = status }
    }

    /// Close a tab by ID
    /// - Parameter tabId: The tab to close
    /// - Returns: true if the tab was closed, false if vetoed by delegate
    @discardableResult
    public func closeTab(_ tabId: TabID) -> Bool {
        guard let (pane, tabIndex) = findTabInternal(tabId) else { return false }
        return closeTab(tabId, with: tabIndex, in: pane)
    }
    
    /// Close a tab by ID in a specific pane.
    /// - Parameter tabId: The tab to close
    /// - Parameter paneId: The pane in which to close the tab
    public func closeTab(_ tabId: TabID, inPane paneId: PaneID) -> Bool {
        guard let pane = internalController.paneState(for: paneId),
              let tabIndex = pane.tabs.firstIndex(where: { $0.id == tabId.id }) else {
            return false
        }
        
        return closeTab(tabId, with: tabIndex, in: pane)
    }
    
    /// Internal helper to close a tab given its index in a pane
    /// - Parameter tabId: The tab to close
    /// - Parameter tabIndex: The position of the tab within the pane
    /// - Parameter pane: The pane in which to close the tab
    private func closeTab(_ tabId: TabID, with tabIndex: Int, in pane: PaneState) -> Bool {
        let tabItem = pane.tabs[tabIndex]
        let tab = Tab(from: tabItem)
        let paneId = pane.id

        // Check with delegate
        if delegate?.splitTabBar(self, shouldCloseTab: tab, inPane: paneId) == false {
            return false
        }

        internalController.closeTab(tabId.id, inPane: pane.id)

        // Notify delegate
        delegate?.splitTabBar(self, didCloseTab: tabId, fromPane: paneId)
        notifyGeometryChange()

        return true
    }

    /// Select a tab by ID
    /// - Parameter tabId: The tab to select
    public func selectTab(_ tabId: TabID) {
        guard let (pane, tabIndex) = findTabInternal(tabId) else { return }

        pane.selectTab(tabId.id)
        internalController.focusPane(pane.id)

        // Notify delegate
        let tab = Tab(from: pane.tabs[tabIndex])
        delegate?.splitTabBar(self, didSelectTab: tab, inPane: pane.id)
    }

    /// Move a tab to a specific pane (and optional index) inside this controller.
    /// - Parameters:
    ///   - tabId: The tab to move.
    ///   - targetPaneId: Destination pane.
    ///   - index: Optional destination index. When nil, appends at the end.
    /// - Returns: true if moved.
    @discardableResult
    public func moveTab(_ tabId: TabID, toPane targetPaneId: PaneID, atIndex index: Int? = nil) -> Bool {
        guard let (sourcePane, sourceIndex) = findTabInternal(tabId) else { return false }
        guard let targetPane = internalController.paneState(for: targetPaneId) else { return false }

        let tabItem = sourcePane.tabs[sourceIndex]
        let movedTab = Tab(from: tabItem)
        let sourcePaneId = sourcePane.id

        if sourcePaneId == targetPane.id {
            let destinationIndex: Int = {
                if let index { return max(0, min(index, sourcePane.tabs.count)) }
                return sourcePane.tabs.count
            }()
            return reorderTab(tabId, toIndex: destinationIndex)
        }

        guard configuration.allowCrossPaneTabMove else { return false }
        internalController.moveTab(tabItem, from: sourcePaneId, to: targetPane.id, atIndex: index)
        delegate?.splitTabBar(self, didMoveTab: movedTab, fromPane: sourcePaneId, toPane: targetPane.id)
        notifyGeometryChange()
        return true
    }

    /// Reorder a tab within its pane and report an actual order change to the delegate.
    /// - Parameters:
    ///   - tabId: The tab to reorder.
    ///   - toIndex: Destination index.
    /// - Returns: true if reordered.
    @discardableResult
    public func reorderTab(_ tabId: TabID, toIndex: Int) -> Bool {
        guard configuration.allowTabReordering else { return false }
        guard let (pane, sourceIndex) = findTabInternal(tabId) else { return false }
        let destinationIndex = max(0, min(toIndex, pane.tabs.count))
        let orderBeforeReorder = pane.tabs.map(\.id)
        pane.moveTab(from: sourceIndex, to: destinationIndex)
        pane.selectTab(tabId.id)
        internalController.focusPane(pane.id)
        let orderAfterReorder = pane.tabs.map(\.id)
        if orderAfterReorder != orderBeforeReorder {
            delegate?.splitTabBar(
                self,
                didReorderTabsInPane: pane.id,
                orderedTabIds: orderAfterReorder.map { TabID(id: $0) }
            )
        }
        if let tabIndex = pane.tabs.firstIndex(where: { $0.id == tabId.id }) {
            let tab = Tab(from: pane.tabs[tabIndex])
            delegate?.splitTabBar(self, didSelectTab: tab, inPane: pane.id)
        }
        notifyGeometryChange()
        return true
    }

    /// Move to previous tab in focused pane
    public func selectPreviousTab() {
        internalController.selectPreviousTab()
        notifyTabSelection()
    }

    /// Move to next tab in focused pane
    public func selectNextTab() {
        internalController.selectNextTab()
        notifyTabSelection()
    }

    // MARK: - Focus Management

    /// Currently focused pane ID
    public var focusedPaneId: PaneID? {
        guard let internalId = internalController.focusedPaneId else { return nil }
        return internalId
    }

    /// Focus a specific pane
    public func focusPane(_ paneId: PaneID) {
        internalController.focusPane(PaneID(id: paneId.id))
        delegate?.splitTabBar(self, didFocusPane: paneId)
    }

    // MARK: - Full Width Tab Mode

    /// Pane IDs whose tab chrome is currently rendered in full-width-tab mode.
    public var fullWidthTabModePaneIds: [PaneID] {
        internalController.rootNode.allPanes
            .filter(\.isFullWidthTabMode)
            .map(\.id)
    }

    /// Set full-width-tab mode for a pane.
    ///
    /// - Parameters:
    ///   - enabled: Whether the pane should render the selected tab as a full-width title header.
    ///   - pane: The pane to update.
    /// - Returns: `true` when the pane exists and was updated; otherwise `false`.
    @discardableResult
    public func setFullWidthTabMode(_ enabled: Bool, inPane pane: PaneID) -> Bool {
        guard let paneState = internalController.paneState(for: pane) else { return false }
        paneState.isFullWidthTabMode = enabled
        return true
    }

    /// Return whether a pane is currently in full-width-tab mode.
    ///
    /// Unknown panes are treated as off and return `false`.
    public func isFullWidthTabMode(inPane pane: PaneID) -> Bool {
        internalController.paneState(for: pane)?.isFullWidthTabMode ?? false
    }

    /// Toggle full-width-tab mode for a pane.
    ///
    /// - Parameter pane: The pane to toggle.
    /// - Returns: The new mode state when the pane exists. Returns `false` without mutating state when the pane is unknown.
    @discardableResult
    public func toggleFullWidthTabMode(inPane pane: PaneID) -> Bool {
        guard let paneState = internalController.paneState(for: pane) else { return false }
        paneState.isFullWidthTabMode.toggle()
        return paneState.isFullWidthTabMode
    }

    /// Request a tab-chrome full-width-tab toggle for a specific tab.
    /// Hosts can intercept this to run their own focus/layout reconciliation.
    @discardableResult
    public func requestTabFullWidthToggle(for tabId: TabID, inPane paneId: PaneID) -> Bool {
        guard let (pane, _) = findTabInternal(tabId),
              pane.id == paneId else { return false }
        if pane.selectedTabId != tabId.id {
            selectTab(tabId)
        }
        if let onTabFullWidthToggleRequest {
            return onTabFullWidthToggleRequest(tabId, paneId)
        }
        return toggleFullWidthTabMode(inPane: paneId)
    }

    // MARK: - Context Menu Shortcut Hints

    /// Keyboard shortcuts to display in tab context menus, keyed by context action.
    /// Set by the host app to sync with its customizable keyboard shortcut settings.
    public var contextMenuShortcuts: [TabContextAction: KeyboardShortcut] = [:]

    // MARK: - Query Methods

    /// Get all tab IDs
    public var allTabIds: [TabID] {
        internalController.rootNode.allPanes.flatMap { pane in
            pane.tabs.map { TabID(id: $0.id) }
        }
    }

    /// Get all pane IDs
    public var allPaneIds: [PaneID] {
        internalController.rootNode.allPaneIds
    }

    /// Get tab metadata by ID
    public func tab(_ tabId: TabID) -> Tab? {
        guard let (pane, tabIndex) = findTabInternal(tabId) else { return nil }
        return Tab(from: pane.tabs[tabIndex])
    }

    /// Get tabs in a specific pane
    public func tabs(inPane paneId: PaneID) -> [Tab] {
        guard let pane = internalController.paneState(for: paneId) else {
            return []
        }
        return pane.tabs.map { Tab(from: $0) }
    }

    /// Get the tab IDs in a specific pane, in tab order.
    ///
    /// Prefer this over `tabs(inPane:)` when only identity or ordering is
    /// wanted. This maps each `TabItem` directly to a `TabID` without building
    /// a `Tab` snapshot and copying its metadata. Together with `TabItem`'s
    /// per-tab observation, this avoids title-driven invalidation for callers
    /// that only read IDs; this method alone does not change observation.
    public func tabIds(inPane paneId: PaneID) -> [TabID] {
        guard let pane = internalController.paneState(for: paneId) else {
            return []
        }
        return pane.tabs.map { TabID(id: $0.id) }
    }

    /// Get the pane that currently owns a tab.
    ///
    /// This lookup is constant time.
    public func paneId(containing tabId: TabID) -> PaneID? {
        internalController.paneId(containing: tabId.id)
    }

    /// Get the selected tab ID in a pane.
    ///
    /// This lookup is constant time and does not scan the pane's tabs.
    public func selectedTabId(inPane paneId: PaneID) -> TabID? {
        internalController.selectedTabId(inPane: paneId).map(TabID.init(id:))
    }

    /// Get selected tab in a pane
    public func selectedTab(inPane paneId: PaneID) -> Tab? {
        guard let pane = internalController.paneState(for: paneId),
              let selected = pane.selectedTab else {
            return nil
        }
        return Tab(from: selected)
    }

    // MARK: - Geometry Query API

    /// Get current layout snapshot with pixel coordinates
    public func layoutSnapshot() -> LayoutSnapshot {
        let containerFrame = internalController.containerFrame
        let paneBounds = internalController.rootNode.computePaneBounds()

        let paneGeometries = paneBounds.map { bounds -> PaneGeometry in
            let pane = internalController.paneState(for: bounds.paneId)
            let pixelFrame = PixelRect(
                x: Double(bounds.bounds.minX * containerFrame.width + containerFrame.origin.x),
                y: Double(bounds.bounds.minY * containerFrame.height + containerFrame.origin.y),
                width: Double(bounds.bounds.width * containerFrame.width),
                height: Double(bounds.bounds.height * containerFrame.height)
            )
            return PaneGeometry(
                paneId: bounds.paneId.id.uuidString,
                frame: pixelFrame,
                selectedTabId: pane?.selectedTabId?.uuidString,
                tabIds: pane?.tabs.map { $0.id.uuidString } ?? []
            )
        }

        return LayoutSnapshot(
            containerFrame: PixelRect(from: containerFrame),
            panes: paneGeometries,
            focusedPaneId: focusedPaneId?.id.uuidString,
            timestamp: Date().timeIntervalSince1970
        )
    }

    /// Get full tree structure for external consumption
    public func treeSnapshot() -> ExternalTreeNode {
        let containerFrame = internalController.containerFrame
        return buildExternalTree(from: internalController.rootNode, containerFrame: containerFrame)
    }

    private func buildExternalTree(from node: SplitNode, containerFrame: CGRect, bounds: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> ExternalTreeNode {
        switch node {
        case .pane(let paneState):
            let pixelFrame = PixelRect(
                x: Double(bounds.minX * containerFrame.width + containerFrame.origin.x),
                y: Double(bounds.minY * containerFrame.height + containerFrame.origin.y),
                width: Double(bounds.width * containerFrame.width),
                height: Double(bounds.height * containerFrame.height)
            )
            let tabs = paneState.tabs.map { ExternalTab(id: $0.id.uuidString, title: $0.title) }
            let paneNode = ExternalPaneNode(
                id: paneState.id.id.uuidString,
                frame: pixelFrame,
                tabs: tabs,
                selectedTabId: paneState.selectedTabId?.uuidString
            )
            return .pane(paneNode)
        }
    }

    /// Update container frame (called when window moves/resizes)
    public func setContainerFrame(_ frame: CGRect) {
        internalController.containerFrame = frame
    }

    /// Notify geometry change to delegate (internal use)
    internal func notifyGeometryChange() {
        let snapshot = layoutSnapshot()
        delegate?.splitTabBar(self, didChangeGeometry: snapshot)
    }

    // MARK: - Private Helpers

    private func findTabInternal(_ tabId: TabID) -> (PaneState, Int)? {
        guard let paneId = internalController.paneId(containing: tabId.id),
              let pane = internalController.paneState(for: paneId),
              let index = pane.tabs.firstIndex(where: { $0.id == tabId.id }) else { return nil }
        return (pane, index)
    }

    private func notifyTabSelection() {
        guard let pane = internalController.focusedPane,
              let tabItem = pane.selectedTab else { return }
        let tab = Tab(from: tabItem)
        delegate?.splitTabBar(self, didSelectTab: tab, inPane: pane.id)
    }
}
