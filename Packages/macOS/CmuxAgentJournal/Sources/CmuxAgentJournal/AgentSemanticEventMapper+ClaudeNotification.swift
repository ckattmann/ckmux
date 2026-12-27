extension AgentSemanticEventMapper {
    /// The prose classifier's verdict for a Claude `Notification` hook payload.
    public enum ClaudeNotificationCue: String, Sendable {
        case permission = "Permission"
        case waiting = "Waiting"
        case error = "Error"
        case completed = "Completed"
        case attention = "Attention"
    }

    /// Whether a Claude `Notification` only reports progress the Stop hook
    /// owns (a finished subagent, or an older client's completion cue).
    ///
    /// - Parameters:
    ///   - notificationType: The payload's structured `notification_type`.
    ///   - cue: The prose classifier's verdict.
    /// - Returns: `true` when the notification must stay silent.
    public func claudeNotificationReportsTurnProgress(
        notificationType: String?,
        cue: ClaudeNotificationCue
    ) -> Bool {
        switch notificationType {
        case "agent_completed": true
        case "permission_prompt", "idle_prompt": false
        default: cue == .completed
        }
    }

    /// Resolves the semantic kind of a Claude `Notification` hook.
    ///
    /// The structured `notification_type` decides first and the prose cue is
    /// the fallback. A type cmux does not know still reaches the user as a
    /// published message when it carries text of its own.
    ///
    /// - Parameters:
    ///   - notificationType: The payload's structured `notification_type`.
    ///   - cue: The prose classifier's verdict.
    ///   - hasMessage: The payload itself carries a non-empty message.
    ///   - followsStopFailure: The session's last recorded hook was a StopFailure.
    ///   - suppressesWaitingState: A waiting cue must not raise needs-input.
    /// - Returns: The semantic kind for the notification candidate.
    public func claudeNotificationKind(
        notificationType: String?,
        cue: ClaudeNotificationCue,
        hasMessage: Bool,
        followsStopFailure: Bool = false,
        suppressesWaitingState: Bool = false
    ) -> AgentJournalEventKind {
        if claudeNotificationReportsTurnProgress(notificationType: notificationType, cue: cue) {
            return .stateChanged
        }
        switch notificationType {
        case "permission_prompt":
            return .approvalRequested
        case "idle_prompt":
            return followsStopFailure ? .stateChanged : .idleObserved
        default:
            switch cue {
            case .permission: return .approvalRequested
            case .waiting: return suppressesWaitingState ? .stateChanged : .questionRequested
            case .error: return .errorReported
            case .completed: return .stateChanged
            case .attention: return hasMessage ? .messagePublished : .stateChanged
            }
        }
    }
}
