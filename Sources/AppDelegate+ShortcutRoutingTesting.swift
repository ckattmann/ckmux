#if DEBUG
import AppKit
import ObjectiveC.runtime

final class DebugShortcutRoutingFocusedWindowOverrideForTesting {
    weak var window: NSWindow?
    weak var keyRepairFirstResponder: NSResponder?
    var focusedWindowCaptureDepth = 0

    var shouldCaptureFocusedWindow: Bool {
        focusedWindowCaptureDepth > 0
    }
}

let debugShortcutRoutingFocusedWindowOverrideForTesting = DebugShortcutRoutingFocusedWindowOverrideForTesting()

private let didInstallShortcutRoutingWindowMakeKeyAndOrderFrontSwizzleForTesting: Void = {
    let targetClass: AnyClass = NSWindow.self
    let originalSelector = #selector(NSWindow.makeKeyAndOrderFront(_:))
    let swizzledSelector = #selector(NSWindow.cmux_makeKeyAndOrderFront(_:))
    guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
          let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
        return
    }
    method_exchangeImplementations(originalMethod, swizzledMethod)
}()

extension AppDelegate {
    func debugSetShortcutRoutingFocusedWindowForTesting(_ window: NSWindow?) {
        debugShortcutRoutingFocusedWindowOverrideForTesting.window = window
        shortcutEventFocusContextCache = nil
        shortcutEventAlternateScreenCache = nil
    }
}

extension NSWindow {
    @objc func cmux_makeKeyAndOrderFront(_ sender: Any?) {
        cmux_makeKeyAndOrderFront(sender)
        guard debugShortcutRoutingFocusedWindowOverrideForTesting.shouldCaptureFocusedWindow else {
            return
        }
        AppDelegate.shared?.debugSetShortcutRoutingFocusedWindowForTesting(self)
    }
}
#endif
