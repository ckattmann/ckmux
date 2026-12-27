import CmuxAgentChat
import Foundation

extension AgentChatTranscriptService {
    /// The registry increments `version` on every accepted mutation; the
    /// Conversations sidebar has no use for the version and skips those bumps.
    static func sidebarProjectionChangedMeaningfully(
        previous: AgentChatSessionRecord?,
        current: AgentChatSessionRecord
    ) -> Bool {
        guard var normalizedPrevious = previous else { return true }
        normalizedPrevious.lastActivityAt = current.lastActivityAt
        normalizedPrevious.version = current.version
        return normalizedPrevious.hookStoreLookupSessionID != current.hookStoreLookupSessionID
            || normalizedPrevious.descriptor != current.descriptor
    }
}
