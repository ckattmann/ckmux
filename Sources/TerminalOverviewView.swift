import AppKit
import Bonsplit
import SwiftUI

enum TerminalOverviewArrangement: String, CaseIterable, Identifiable {
    case byWorkspace
    case newestFirst
    case inbox

    var id: String { rawValue }

    var label: String {
        switch self {
        case .byWorkspace:
            String(localized: "terminalOverview.arrangement.byWorkspace", defaultValue: "By Workspace")
        case .newestFirst:
            String(localized: "terminalOverview.arrangement.newestFirst", defaultValue: "Newest First")
        case .inbox:
            String(localized: "terminalOverview.arrangement.inbox", defaultValue: "Inbox")
        }
    }
}

struct TerminalOverviewView: View {
    @ObservedObject var tabManager: TabManager
    let onOpen: (TerminalOverviewRow) -> Void
    @StateObject private var model = TerminalOverviewModel()
    @State private var filterText = ""
    @State private var dropHover: TerminalOverviewDropHover?
    @AppStorage("terminalOverview.arrangement") private var arrangement: TerminalOverviewArrangement = .byWorkspace

    private static let contentMaxWidthPt: CGFloat = 960

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    content
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: Self.contentMaxWidthPt)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("TerminalOverview")
        .onAppear { model.attach(tabManager) }
        .onDisappear { model.detach() }
    }

    @ViewBuilder
    private var content: some View {
        switch arrangement {
        case .byWorkspace:
            let sections = filteredSections
            if sections.isEmpty {
                emptyState
            } else {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.rows) { row in
                            rowView(row, showsWorkspace: false, isDropTarget: dropHover?.workspaceId == section.id)
                                .onDrop(
                                    of: BonsplitTabDragPayload.dropContentTypes,
                                    delegate: dropDelegate(workspaceId: section.id, elementId: row.id)
                                )
                        }
                    } header: {
                        sectionHeader(section)
                            .onDrop(
                                of: BonsplitTabDragPayload.dropContentTypes,
                                delegate: dropDelegate(workspaceId: section.id, elementId: section.id)
                            )
                    }
                }
            }
        case .newestFirst:
            let rows = model.newestFirstRows.filter(matchesFilter)
            if rows.isEmpty {
                emptyState
            } else {
                ForEach(rows) { row in
                    rowView(row, showsWorkspace: true, isDropTarget: false)
                }
                .padding(.top, 8)
            }
        case .inbox:
            let inboxRows = model.inboxRows
            let rows = inboxRows.filter(matchesFilter)
            if rows.isEmpty {
                inboxEmptyState(hasAgentTerminals: !inboxRows.isEmpty)
            } else {
                ForEach(rows) { row in
                    rowView(row, showsWorkspace: true, isDropTarget: false, showsMessage: true)
                }
                .padding(.top, 8)
            }
        }
    }

    private var totalCount: Int {
        model.sections.reduce(0) { $0 + $1.rows.count }
    }

    private var filteredSections: [TerminalOverviewWorkspaceSection] {
        model.sections.compactMap { section in
            let rows = section.rows.filter(matchesFilter)
            return rows.isEmpty ? nil : TerminalOverviewWorkspaceSection(
                id: section.id,
                title: section.title,
                isSelected: section.isSelected,
                rows: rows
            )
        }
    }

    private func matchesFilter(_ row: TerminalOverviewRow) -> Bool {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let inboxFields = arrangement == .inbox ? [row.agentName, row.lastMessage] : []
        return ([row.title, row.workspaceTitle, row.directory, row.agentStatus?.text] + inboxFields)
            .compactMap { $0 }
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(String(localized: "terminalOverview.title", defaultValue: "Terminals"))
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .fixedSize()
            Text(totalCount, format: .number)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            Picker(selection: $arrangement) {
                ForEach(TerminalOverviewArrangement.allCases) { option in
                    Text(option.label).tag(option)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            TextField(
                String(localized: "terminalOverview.filter.placeholder", defaultValue: "Filter terminals"),
                text: $filterText
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 200)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: Self.contentMaxWidthPt)
        .frame(maxWidth: .infinity)
    }

    private func sectionHeader(_ section: TerminalOverviewWorkspaceSection) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(section.title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Text(section.rows.count, format: .number)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
        }
        .foregroundStyle(dropHover?.workspaceId == section.id ? Color.accentColor : Color.primary)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            if dropHover?.workspaceId == section.id {
                Rectangle().fill(Color.accentColor).frame(height: 2)
            }
        }
        .contentShape(Rectangle())
    }

    private func dropDelegate(workspaceId: UUID, elementId: UUID) -> TerminalOverviewWorkspaceDropDelegate {
        TerminalOverviewWorkspaceDropDelegate(workspaceId: workspaceId, elementId: elementId, hover: $dropHover)
    }

    private func rowView(
        _ row: TerminalOverviewRow,
        showsWorkspace: Bool,
        isDropTarget: Bool,
        showsMessage: Bool = false
    ) -> some View {
        TerminalOverviewListRow(
            row: row,
            showsWorkspace: showsWorkspace,
            showsMessage: showsMessage,
            isDropTarget: isDropTarget,
            groups: model.groups,
            canMove: { groupId in canMove(row, to: groupId) },
            onOpen: { onOpen(row) },
            onMove: { groupId in move(row, to: groupId) }
        )
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(totalCount == 0
                ? String(localized: "terminalOverview.empty", defaultValue: "No open terminals")
                : String(localized: "terminalOverview.noMatches", defaultValue: "No terminals match the filter"))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private func inboxEmptyState(hasAgentTerminals: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(hasAgentTerminals
                ? String(localized: "terminalOverview.noMatches", defaultValue: "No terminals match the filter")
                : String(localized: "terminalOverview.inbox.empty", defaultValue: "No agent terminals"))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private func canMove(_ row: TerminalOverviewRow, to groupId: UUID?) -> Bool {
        AppDelegate.shared?.canMoveTerminal(panelId: row.id, toWorkspaceGroup: groupId, in: tabManager) ?? false
    }

    private func move(_ row: TerminalOverviewRow, to groupId: UUID?) {
        guard AppDelegate.shared?.moveTerminal(panelId: row.id, toWorkspaceGroup: groupId, in: tabManager) == true else {
            NSSound.beep()
            return
        }
    }
}

private struct TerminalOverviewListRow: View {
    let row: TerminalOverviewRow
    let showsWorkspace: Bool
    var showsMessage = false
    let isDropTarget: Bool
    let groups: [WorkspaceGroupMenuSnapshot.Item]
    let canMove: (UUID?) -> Bool
    let onOpen: () -> Void
    let onMove: (UUID?) -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: showsMessage ? .top : .center, spacing: 10) {
            activityIndicator
                .frame(width: 16, height: showsMessage ? 16 : nil)
            if showsMessage {
                inboxText
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
            }
            Spacer(minLength: 12)
            stateLabel
            timeLabel
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 90, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(
                    isDropTarget ? Color.accentColor : (row.isFocused ? Color.accentColor.opacity(0.7) : Color.clear),
                    lineWidth: isDropTarget ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onOpen)
        .overlay(TerminalOverviewRowDragSource(row: row, onClick: onOpen))
        .contextMenu {
            Button(String(localized: "terminalOverview.open", defaultValue: "Open"), action: onOpen)
            Menu(String(localized: "terminalOverview.moveToGroup", defaultValue: "Move to Group")) {
                moveMenuItems
            }
        }
    }

    private var inboxText: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if row.isUnread {
                    Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                }
                Text(verbatim: "\(row.workspaceTitle) · \(row.title)")
                    .font(.system(size: 13, weight: row.isUnread ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let agentName = row.agentName {
                    Text(agentName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            if let message = row.lastMessage {
                Text(verbatim: message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(String(localized: "terminalOverview.inbox.noMessage", defaultValue: "No message yet"))
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var timeLabel: some View {
        if !showsMessage {
            Text(row.createdAt, style: .relative)
        } else if let lastMessageAt = row.lastMessageAt {
            Text(lastMessageAt, style: .relative)
        } else {
            Text(verbatim: "")
        }
    }

    private var indicatorStatus: TabStatus? {
        showsMessage && row.needsInput ? .needsInput : row.status
    }

    private var rowFill: Color {
        if isDropTarget { return Color.accentColor.opacity(0.22) }
        return isHovered ? Color.primary.opacity(0.06) : Color.clear
    }

    private var subtitle: String? {
        let directory = row.directory.flatMap { $0.isEmpty ? nil : ($0 as NSString).abbreviatingWithTildeInPath }
        let parts = [showsWorkspace ? row.workspaceTitle : nil, directory].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var activityIndicator: some View {
        if let status = indicatorStatus, let symbolName = status.symbolName {
            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(status.colorHex.flatMap { Color(hex: $0) } ?? Color.secondary)
                .help(status.text)
        } else {
            Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1).frame(width: 8, height: 8)
        }
    }

    @ViewBuilder
    private var stateLabel: some View {
        if showsMessage, let status = indicatorStatus {
            statePill(text: status.text, icon: nil, colorHex: status.colorHex)
        } else if let agent = row.agentStatus {
            statePill(text: agent.text, icon: agent.icon, colorHex: agent.colorHex)
        } else {
            Text(activityText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func statePill(text: String, icon: String?, colorHex: String?) -> some View {
        let tint = colorHex.flatMap { Color(hex: $0) } ?? Color.secondary
        return HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 10))
            }
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.12)))
    }

    private var activityText: String {
        switch row.activity {
        case .running: String(localized: "terminalOverview.activity.running", defaultValue: "Running")
        case .idle: String(localized: "terminalOverview.activity.idle", defaultValue: "Idle")
        case .unknown: ""
        }
    }

    @ViewBuilder
    private var moveMenuItems: some View {
        ForEach(groups) { group in
            Button {
                onMove(group.id)
            } label: {
                if row.groupId == group.id {
                    Label(group.name, systemImage: "checkmark")
                } else {
                    Text(group.name)
                }
            }
            .disabled(row.groupId == group.id || !canMove(group.id))
        }
        if !groups.isEmpty {
            Divider()
        }
        Button(String(localized: "terminalOverview.removeFromGroup", defaultValue: "Remove from Group")) {
            onMove(nil)
        }
        .disabled(row.groupId == nil || !canMove(nil))
    }
}

struct TerminalOverviewDropHover: Equatable {
    let workspaceId: UUID
    let elementId: UUID
}

/// Accepts a dragged tab on one workspace section of the overview.
@MainActor
struct TerminalOverviewWorkspaceDropDelegate: DropDelegate {
    let workspaceId: UUID
    let elementId: UUID
    @Binding var hover: TerminalOverviewDropHover?

    private var movableTabId: UUID? {
        guard let app = AppDelegate.shared,
              let transfer = BonsplitTabDragPayload.currentTransfer(registry: app.tabDragTransferRegistry),
              let source = app.locateBonsplitSurface(tabId: transfer.tab.id),
              source.workspaceId != workspaceId,
              app.canMoveBonsplitTab(tabId: transfer.tab.id, toWorkspace: workspaceId) else {
            return nil
        }
        return transfer.tab.id
    }

    func validateDrop(info: DropInfo) -> Bool {
        movableTabId != nil
    }

    func dropEntered(info: DropInfo) {
        guard movableTabId != nil else { return }
        hover = TerminalOverviewDropHover(workspaceId: workspaceId, elementId: elementId)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: movableTabId == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        if hover?.elementId == elementId { hover = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        hover = nil
        guard let app = AppDelegate.shared, let tabId = movableTabId else { return false }
        let moved = app.moveBonsplitTab(tabId: tabId, toWorkspace: workspaceId, focus: false, focusWindow: false)
        if moved { app.finishAcceptedBonsplitTabDrop() }
        return moved
    }
}

/// Transparent pointer source over one overview row: a click opens it, a drag carries its tab.
struct TerminalOverviewRowDragSource: NSViewRepresentable {
    let row: TerminalOverviewRow
    let onClick: @MainActor () -> Void

    func makeNSView(context: Context) -> TerminalOverviewRowDragSourceView {
        TerminalOverviewRowDragSourceView(row: row, onClick: onClick)
    }

    func updateNSView(_ nsView: TerminalOverviewRowDragSourceView, context: Context) {
        nsView.row = row
        nsView.onClick = onClick
    }
}

@MainActor
final class TerminalOverviewRowDragSourceView: NSView {
    var row: TerminalOverviewRow
    var onClick: @MainActor () -> Void
    private var pendingMouseDown: (event: NSEvent, point: NSPoint)?
    private var dragSource: TerminalOverviewTabDragSource?
    private let dragThresholdSquaredPt: CGFloat = 16

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(row: TerminalOverviewRow, onClick: @escaping @MainActor () -> Void) {
        self.row = row
        self.onClick = onClick
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point), let event = NSApp.currentEvent else { return nil }
        switch event.type {
        case .leftMouseDown:
            return event.modifierFlags.contains(.control) ? nil : self
        case .leftMouseDragged, .leftMouseUp:
            return self
        default:
            return nil
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pendingMouseDown = (event, convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pendingMouseDown else { return }
        let point = convert(event.locationInWindow, from: nil)
        let deltaX = point.x - pendingMouseDown.point.x
        let deltaY = point.y - pendingMouseDown.point.y
        guard deltaX * deltaX + deltaY * deltaY >= dragThresholdSquaredPt else { return }
        self.pendingMouseDown = nil
        beginTabDrag(mouseDownEvent: pendingMouseDown.event)
    }

    override func mouseUp(with event: NSEvent) {
        guard pendingMouseDown != nil else { return }
        pendingMouseDown = nil
        onClick()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        pendingMouseDown = nil
    }

    private func beginTabDrag(mouseDownEvent: NSEvent) {
        guard bounds.width > 0, bounds.height > 0,
              let app = AppDelegate.shared,
              let workspace = app.workspaceFor(tabId: row.workspaceId),
              let surfaceId = workspace.surfaceIdFromPanelId(row.id),
              let tab = workspace.bonsplitController.tab(surfaceId),
              let paneId = workspace.paneId(forPanelId: row.id) else {
            return
        }
        let registry = app.tabDragTransferRegistry
        guard let registration = registry.register(TabDragTransfer(tab: tab, sourcePaneId: paneId)) else { return }
        dragSource?.finish()
        let source = TerminalOverviewTabDragSource(registration: registration, registry: registry) { [weak self] in
            self?.dragSource = nil
        }
        dragSource = source
        let item = NSDraggingItem(pasteboardWriter: registration.pasteboardItem)
        item.setDraggingFrame(bounds, contents: dragImage() ?? NSImage(size: bounds.size))
        let session = beginDraggingSession(with: [item], event: mouseDownEvent, source: source)
        session.animatesToStartingPositionsOnCancelOrFail = false
        source.bind(sourceView: self)
    }

    private func dragImage() -> NSImage? {
        guard let contentView = window?.contentView else { return nil }
        let contentFrame = convert(bounds, to: contentView)
        guard let representation = contentView.bitmapImageRepForCachingDisplay(in: contentFrame) else { return nil }
        contentView.cacheDisplay(in: contentFrame, to: representation)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(representation)
        return image
    }
}

/// Retained native source that revokes the tab capability when the drag ends.
@MainActor
final class TerminalOverviewTabDragSource: NSObject, NSDraggingSource {
    private let registration: TabDragTransferRegistration
    private let registry: TabDragTransferRegistry
    private let onEnd: @MainActor () -> Void
    private var isFinished = false
    private var sourceView: NSView?

    init(
        registration: TabDragTransferRegistration,
        registry: TabDragTransferRegistry,
        onEnd: @escaping @MainActor () -> Void
    ) {
        self.registration = registration
        self.registry = registry
        self.onEnd = onEnd
    }

    func bind(sourceView: NSView) {
        guard !isFinished else { return }
        self.sourceView = sourceView
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        finish()
        registration.clearResidualCapability(from: session.draggingPasteboard)
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        registry.endNativeDrag(registration)
        AppDelegate.shared?.liveTabDragCapabilityResolver.invalidate()
        sourceView = nil
        onEnd()
    }
}
