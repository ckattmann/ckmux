import Foundation
import Testing
@testable import CmuxNotifications

struct NotificationUserPresenceTests {
    @Test(arguments: [
        (0.0, false),
        (59.9, false),
        (60.0, true),
        (3600.0, true),
    ])
    func userIsAwayAtTheIdleThreshold(idleDurationSeconds: TimeInterval, expected: Bool) {
        let presence = NotificationUserPresence(idleDurationSeconds: { idleDurationSeconds })
        #expect(presence.isUserAway == expected)
    }

    @Test func focusedAppStaysFocusedWhileTheUserIsPresent() {
        let presence = NotificationUserPresence(idleDurationSeconds: { 5 })
        #expect(presence.isAppFocusedForDelivery(isAppFocused: true))
        #expect(!presence.isAppFocusedForDelivery(isAppFocused: false))
    }

    @Test func focusedAppIsUnattendedOnceTheUserWalkedAway() {
        let presence = NotificationUserPresence(
            idleDurationSeconds: { NotificationUserPresence.focusedPaneIdleThresholdSeconds }
        )
        #expect(!presence.isAppFocusedForDelivery(isAppFocused: true))
        #expect(!presence.isAppFocusedForDelivery(isAppFocused: false))
    }

    @Test func systemIdleDurationIsReadable() {
        #expect(NotificationUserPresence.systemIdleDurationSeconds() >= 0)
    }
}
