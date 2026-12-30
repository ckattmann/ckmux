extension KeyboardShortcutSettings {
    // MARK: - Backwards-Compatible API (call-sites can migrate gradually)

    // Defaults (used by settings reset + recorder button initial title)
    static let showNotificationsDefault = Action.showNotifications.defaultShortcut
    static let jumpToUnreadDefault = Action.jumpToUnread.defaultShortcut
}
