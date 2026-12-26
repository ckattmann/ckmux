import AppKit
import Combine
import CmuxFoundation
import SwiftUI

@MainActor
final class WindowToolbarController: NSObject, NSToolbarDelegate {
    private let commandItemIdentifier = NSToolbarItem.Identifier("cmux.focusedCommand")
    private let layoutModeItemIdentifier = NSToolbarItem.Identifier("cmux.layoutMode")

    private weak var tabManager: TabManager?

    private var commandLabels: [ObjectIdentifier: NSTextField] = [:]
    private var layoutModeControls: [ObjectIdentifier: NSSegmentedControl] = [:]
    private var observers: [NSObjectProtocol] = []
    private let focusedCommandUpdateCoalescer = NotificationBurstCoalescer(delay: 1.0 / 30.0)

    override init() {
        super.init()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func scheduleFocusedCommandTextUpdate() {
        focusedCommandUpdateCoalescer.signal { [weak self] in
            self?.updateFocusedCommandText()
        }
    }

    private func updateFocusedCommandText() {
        guard let tabManager else { return }
        let text: String
        if let selectedId = tabManager.selectedTabId,
           let tab = tabManager.tabs.first(where: { $0.id == selectedId }) {
            let title = tabManager.resolvedWorkspaceDisplayTitle(for: tab)
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
            text = title.isEmpty ? "Cmd: —" : "Cmd: \(title)"
        } else {
            text = "Cmd: —"
        }

        for label in commandLabels.values {
            if label.stringValue != text {
                label.stringValue = text
            }
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [layoutModeItemIdentifier, commandItemIdentifier, .flexibleSpace]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [layoutModeItemIdentifier, commandItemIdentifier, .flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if itemIdentifier == commandItemIdentifier {
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let label = NSTextField(labelWithString: "Cmd: —")
            label.font = GlobalFontMagnification.systemFont(ofSize: 12, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            item.view = label
            commandLabels[ObjectIdentifier(toolbar)] = label
            scheduleFocusedCommandTextUpdate()
            return item
        }

        if itemIdentifier == layoutModeItemIdentifier {
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let segmented = NSSegmentedControl()
            segmented.segmentStyle = .texturedRounded
            segmented.trackingMode = .selectOne
            segmented.segmentCount = 2
            segmented.controlSize = .small
            segmented.setImage(
                NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil),
                forSegment: LayoutModeSegment.splits.rawValue
            )
            segmented.setImage(
                NSImage(systemSymbolName: "square.on.square.dashed", accessibilityDescription: nil),
                forSegment: LayoutModeSegment.canvas.rawValue
            )
            segmented.setToolTip(
                String(localized: "toolbar.layout.splits", defaultValue: "Split panes"),
                forSegment: LayoutModeSegment.splits.rawValue
            )
            segmented.setToolTip(
                String(localized: "toolbar.layout.canvas", defaultValue: "Canvas"),
                forSegment: LayoutModeSegment.canvas.rawValue
            )
            segmented.target = self
            segmented.action = #selector(layoutModeSegmentChanged(_:))
            item.view = segmented
            item.label = String(localized: "toolbar.layout.label", defaultValue: "Layout")
            item.toolTip = String(localized: "shortcut.toggleCanvasLayout.label", defaultValue: "Toggle Canvas Layout")
            layoutModeControls[ObjectIdentifier(toolbar)] = segmented
            updateLayoutModeSelection()
            return item
        }

        return nil
    }

    // MARK: - Layout mode toggle

    private enum LayoutModeSegment: Int {
        case splits = 0
        case canvas = 1
    }

    @objc private func layoutModeSegmentChanged(_ sender: NSSegmentedControl) {
        guard let workspace = tabManager?.selectedWorkspace else { return }
        let target: WorkspaceLayoutMode = sender.selectedSegment == LayoutModeSegment.canvas.rawValue ? .canvas : .splits
    }

    private func updateLayoutModeSelection() {
        let mode = tabManager?.selectedWorkspace?.layoutMode ?? .splits
        let segment = mode == .canvas ? LayoutModeSegment.canvas.rawValue : LayoutModeSegment.splits.rawValue
        for control in layoutModeControls.values where control.selectedSegment != segment {
            control.selectedSegment = segment
        }
    }

}
