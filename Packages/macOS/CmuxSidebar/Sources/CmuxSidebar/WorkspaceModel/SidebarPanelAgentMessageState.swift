public import Foundation

/// The last message an agent wrote in one panel.
public struct SidebarPanelAgentMessageState: Equatable, Sendable, Codable {
    /// Longest stored message, in characters.
    public static let maxMessageLength = 2_000

    /// The message text, trimmed and capped at ``maxMessageLength``.
    public let message: String
    /// When the message arrived.
    public let receivedAt: Date

    /// Creates a state from raw agent text; `nil` when the text is blank.
    public init?(rawMessage: String?, receivedAt: Date) {
        guard let trimmed = rawMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        if trimmed.count > Self.maxMessageLength {
            let head = trimmed.prefix(Self.maxMessageLength)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            message = head + "…"
        } else {
            message = trimmed
        }
        self.receivedAt = receivedAt
    }
}

/// Ordering of agent inbox rows: needs input, then unread, then newest message.
public struct SidebarAgentInboxSortKey: Equatable, Sendable {
    /// Whether the agent is blocked on the user.
    public let needsInput: Bool
    /// Whether the panel has unread activity.
    public let isUnread: Bool
    /// When the last agent message arrived, if any.
    public let lastMessageAt: Date?

    /// Creates a sort key.
    public init(needsInput: Bool, isUnread: Bool, lastMessageAt: Date?) {
        self.needsInput = needsInput
        self.isUnread = isUnread
        self.lastMessageAt = lastMessageAt
    }

    /// Whether `lhs` sorts strictly before `rhs`.
    public static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.needsInput != rhs.needsInput { return lhs.needsInput }
        if lhs.isUnread != rhs.isUnread { return lhs.isUnread }
        switch (lhs.lastMessageAt, rhs.lastMessageAt) {
        case let (lhsAt?, rhsAt?): return lhsAt > rhsAt
        case (_?, nil): return true
        case (nil, _): return false
        }
    }

    /// Sorts `items` by their keys, keeping the input order among equal keys.
    public static func sorted<Item>(_ items: [Item], key: (Item) -> Self) -> [Item] {
        items.enumerated()
            .map { (offset: $0.offset, key: key($0.element), item: $0.element) }
            .sorted { lhs, rhs in
                if precedes(lhs.key, rhs.key) { return true }
                if precedes(rhs.key, lhs.key) { return false }
                return lhs.offset < rhs.offset
            }
            .map(\.item)
    }
}
