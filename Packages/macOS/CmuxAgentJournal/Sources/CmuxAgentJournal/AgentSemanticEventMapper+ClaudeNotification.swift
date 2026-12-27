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

    /// Resolves the semantic kind of a Claude `Notification` hook: the structured
    /// type decides first, the prose cue is the fallback, and unknown types with text are published.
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
