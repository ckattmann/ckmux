import AppKit
import Foundation

@MainActor
extension AppDelegate {
    private final class SavedLayoutContextMenuActionBox: NSObject {
        let windowId: UUID
        let layoutName: String

        init(windowId: UUID, layoutName: String) {
            self.windowId = windowId
            self.layoutName = layoutName
        }
    }

    func requestSavedLayoutSave(preferredWindow: NSWindow? = nil) {
        NotificationCenter.default.post(
            name: .savedLayoutSaveRequested,
            object: preferredWindow ?? shortcutRoutingActiveWindow
        )
    }

    func handleSavedLayoutShortcut(_ event: NSEvent) -> Bool {
        guard matchConfiguredShortcut(event: event, action: .saveLayoutTemplate) else {
            return false
        }
        requestSavedLayoutSave(preferredWindow: commandPaletteWindowForShortcutEvent(event) ?? event.window ?? shortcutRoutingActiveWindow)
        return true
    }

    @objc private func performSavedLayoutContextMenuItem(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? SavedLayoutContextMenuActionBox,
              let context = mainWindowContexts.values.first(where: { $0.windowId == box.windowId }),
              resolvedWindow(for: context) != nil else {
            NSSound.beep()
            return
        }

        do {
            guard let layout = try SavedLayoutStore().layout(named: box.layoutName) else {
                NSSound.beep()
                return
            }
            if context.tabManager.openWorkspace(fromSavedLayout: layout, cwdOverride: nil, focus: true) == nil {
                NSSound.beep()
            }
        } catch {
            NSSound.beep()
        }
    }
}
