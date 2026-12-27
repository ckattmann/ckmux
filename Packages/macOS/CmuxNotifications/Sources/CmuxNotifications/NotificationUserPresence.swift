internal import CoreGraphics
public import Foundation

/// Decides whether a focused pane still has the user's attention.
///
/// A pane that is selected in the key window only suppresses a banner and its
/// sound while the user is actually at the machine.
public struct NotificationUserPresence: Sendable {
    /// System-wide input idle time after which a focused pane counts as unattended.
    public static let focusedPaneIdleThresholdSeconds: TimeInterval = 60

    private let idleDurationSeconds: @Sendable () -> TimeInterval

    /// Creates a presence reader.
    /// - Parameter idleDurationSeconds: Seconds since the last system-wide input event.
    public init(
        idleDurationSeconds: @escaping @Sendable () -> TimeInterval = NotificationUserPresence.systemIdleDurationSeconds
    ) {
        self.idleDurationSeconds = idleDurationSeconds
    }

    /// Whether the user has been idle long enough to have walked away.
    public var isUserAway: Bool {
        idleDurationSeconds() >= Self.focusedPaneIdleThresholdSeconds
    }

    /// Whether the app counts as focused when deciding how to deliver a notification.
    /// - Parameter isAppFocused: A main window is key in the active app.
    public func isAppFocusedForDelivery(isAppFocused: Bool) -> Bool {
        isAppFocused && !isUserAway
    }

    /// Seconds since the last keyboard, pointer, or other input event in this login session.
    public static func systemIdleDurationSeconds() -> TimeInterval {
        guard let anyInputEventType = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInputEventType)
    }
}
