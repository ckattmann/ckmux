import AppKit

/// Owns a transient warning above AppKit portals without taking keyboard focus.
@MainActor
final class SurfaceDropFeedback {
    private var badgeView: FileDropHintBadgeView?

    func clear() {
        badgeView?.hideImmediately()
        badgeView?.removeFromSuperview()
    }
}
