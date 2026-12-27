import AppKit
import ObjectiveC
import SwiftUI

private var workspacePaneWindowOverlayKey: UInt8 = 0
private let workspacePaneOverlayContainerIdentifier = NSUserInterfaceItemIdentifier("cmux.workspacePane.overlay.container")

@MainActor
final class WindowWorkspacePaneOverlayController: NSObject {
    private weak var window: NSWindow?
    private let containerView = PassthroughWindowOverlayContainerView(frame: .zero)
    private let model = WorkspacePaneOverlayModel()
    private let hostingView: NSHostingView<WorkspacePaneOverlayView>
    private let chromeComposition = AppWindowChromeComposition()
    private var installConstraints: [NSLayoutConstraint] = []
    private weak var installedReferenceView: NSView?
    private var lastRenderState: WorkspacePaneOverlayRenderState?

    /// Geometry supplied to the overlay is measured in this view's coordinates.
    var coordinateReferenceView: NSView? {
        ensureInstalled() ? installedReferenceView : nil
    }

    static func controller(for window: NSWindow, createIfNeeded: Bool) -> WindowWorkspacePaneOverlayController? {
        if let existing = objc_getAssociatedObject(window, &workspacePaneWindowOverlayKey) as? WindowWorkspacePaneOverlayController {
            return existing
        }
        guard createIfNeeded else { return nil }
        let controller = WindowWorkspacePaneOverlayController(window: window)
        objc_setAssociatedObject(window, &workspacePaneWindowOverlayKey, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return controller
    }

    init(window: NSWindow) {
        self.window = window
        self.hostingView = NSHostingView(
            rootView: WorkspacePaneOverlayView(
                unreadRects: [],
                flashRect: nil,
                activePaneBorderRect: nil,
                activePaneBorderColorHex: nil,
                flashStartedAt: nil,
                flashReason: nil,
                workspaceAttentionColor: WorkspaceAttentionColor(configuredHex: nil)
            )
        )
        super.init()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = NSColor.clear.cgColor
        containerView.isHidden = true
        containerView.alphaValue = 0
        containerView.identifier = workspacePaneOverlayContainerIdentifier
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        containerView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.topAnchor.constraint(equalTo: containerView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            hostingView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
        ])
        _ = ensureInstalled()
    }

    @discardableResult
    private func ensureInstalled() -> Bool {
        guard let window,
              let target = chromeComposition
                .contentOverlayTargetResolver
                .installationTarget(for: window) else { return false }

        if containerView.superview !== target.container || installedReferenceView !== target.reference {
            NSLayoutConstraint.deactivate(installConstraints)
            installConstraints.removeAll()
            containerView.removeFromSuperview()
            target.container.addSubview(containerView, positioned: .above, relativeTo: target.reference)
            installConstraints = [
                containerView.topAnchor.constraint(equalTo: target.reference.topAnchor),
                containerView.bottomAnchor.constraint(equalTo: target.reference.bottomAnchor),
                containerView.leadingAnchor.constraint(equalTo: target.reference.leadingAnchor),
                containerView.trailingAnchor.constraint(equalTo: target.reference.trailingAnchor),
            ]
            NSLayoutConstraint.activate(installConstraints)
            installedReferenceView = target.reference
        }

        return true
    }

    func update(state: WorkspacePaneOverlayRenderState?) {
        guard ensureInstalled() else { return }

        if state == nil, lastRenderState == nil, containerView.isHidden {
            return
        }
        if let state, state == lastRenderState {
            return
        }

        if let state {
            lastRenderState = state
            model.apply(state)
            hostingView.rootView = WorkspacePaneOverlayView(
                unreadRects: model.unreadRects,
                flashRect: model.flashRect,
                activePaneBorderRect: model.activePaneBorderRect,
                activePaneBorderColorHex: model.activePaneBorderColorHex,
                flashStartedAt: model.flashStartedAt,
                flashReason: model.flashReason,
                workspaceAttentionColor: model.workspaceAttentionColor
            )
            containerView.alphaValue = 1
            containerView.isHidden = false
        } else {
            lastRenderState = nil
            model.clear()
            hostingView.rootView = WorkspacePaneOverlayView(
                unreadRects: [],
                flashRect: nil,
                activePaneBorderRect: nil,
                activePaneBorderColorHex: nil,
                flashStartedAt: nil,
                flashReason: nil,
                workspaceAttentionColor: WorkspaceAttentionColor(configuredHex: nil)
            )
            containerView.alphaValue = 0
            containerView.isHidden = true
        }
    }

}
