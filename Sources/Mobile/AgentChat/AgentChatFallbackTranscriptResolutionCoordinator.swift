import CmuxMobileHost
import Foundation

/// Coalesces explicit transcript fallback lookups and cancels them with the
/// owning agent-session lifecycle.
@MainActor
final class AgentChatFallbackTranscriptResolutionCoordinator {
    typealias Resolver = @Sendable (
        AgentChatSessionRecord,
        ContinuousClock.Instant
    ) async -> String?

    private var pendingResolutions: [
        String: (
            id: UUID,
            deadline: ContinuousClock.Instant,
            resolverTask: Task<Void, Never>?,
            deadlineTask: Task<Void, Never>?,
            waiters: [UUID: CheckedContinuation<String?, Never>],
            expired: Bool
        )
    ] = [:]
    private let resolver: Resolver
    private let timeout: Duration

    init(
        transcriptResolver: AgentChatTranscriptResolver,
        resolver: Resolver? = nil,
        timeout: Duration
    ) {
        self.timeout = timeout
        self.resolver = resolver ?? { record, deadline in
            await Self.resolveTranscriptPath(
                resolver: transcriptResolver,
                record: record,
                deadline: deadline
            )
        }
    }

    func cancel(sessionID: String) {
        guard let pending = pendingResolutions.removeValue(forKey: sessionID) else { return }
        // Cancellation is cooperative. Keep the global slot occupied until the
        // resolver actually returns so non-cooperative scans stay bounded.
        pending.resolverTask?.cancel()
        pending.deadlineTask?.cancel()
        for continuation in pending.waiters.values {
            continuation.resume(returning: nil)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    nonisolated private static func resolveTranscriptPath(
        resolver: AgentChatTranscriptResolver,
        record: AgentChatSessionRecord,
        deadline: ContinuousClock.Instant
    ) async -> String? {
        resolver.transcriptPath(for: record, deadline: deadline)
    }
}
