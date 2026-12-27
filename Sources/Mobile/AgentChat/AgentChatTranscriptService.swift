import CMUXAgentLaunch
import CmuxAgentChat
import CmuxTerminal
import CmuxTerminalCore
import Foundation

/// Mac-side facade for the agent chat surface: tracks sessions from hook
/// events and publishes sidebar revisions.
@MainActor
final class AgentChatTranscriptService {
    let registry: AgentChatSessionRegistry
    let resolver: AgentChatTranscriptResolver
    private var didShutdown = false

    struct SidebarRevisionSnapshot: Sendable, Equatable {
        let liveRevision: UInt64
        let historyRevision: UInt64
    }

    private var sidebarLiveRevision: UInt64 = 0
    private var sidebarHistoryRevision: UInt64 = 0
    private var sidebarChangeObservers: [UUID: AsyncStream<SidebarRevisionSnapshot>.Continuation] = [:]

    var sidebarRevisionSnapshot: SidebarRevisionSnapshot {
        SidebarRevisionSnapshot(
            liveRevision: sidebarLiveRevision,
            historyRevision: sidebarHistoryRevision
        )
    }

    /// Typed observation owned by the authoritative session service. The
    /// newest revision pair subsumes any unread changes, so bursts coalesce
    /// without losing a history invalidation.
    func sidebarChanges() -> AsyncStream<SidebarRevisionSnapshot> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let id = UUID()
            sidebarChangeObservers[id] = continuation
            continuation.yield(sidebarRevisionSnapshot)
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in self?.sidebarChangeObservers[id] = nil }
            }
        }
    }

    private func publishSidebarChange(liveChanged: Bool, historyChanged: Bool) {
        guard liveChanged || historyChanged else { return }
        if liveChanged { sidebarLiveRevision &+= 1 }
        if historyChanged { sidebarHistoryRevision &+= 1 }
        let snapshot = sidebarRevisionSnapshot
        var terminatedIDs: [UUID] = []
        for (id, continuation) in sidebarChangeObservers {
            if case .terminated = continuation.yield(snapshot) {
                terminatedIDs.append(id)
            }
        }
        for id in terminatedIDs {
            sidebarChangeObservers[id] = nil
        }
    }

    /// Creates the service with a hook-store-backed registry.
    ///
    /// - Parameter resolver: Transcript path resolver.
    convenience init(resolver: AgentChatTranscriptResolver = AgentChatTranscriptResolver()) {
        self.init(registry: AgentChatSessionRegistry(), resolver: resolver)
    }

    /// Creates the service with explicit dependencies.
    ///
    /// - Parameters:
    ///   - registry: Session registry.
    ///   - resolver: Transcript path resolver.
    init(
        registry: AgentChatSessionRegistry,
        resolver: AgentChatTranscriptResolver = AgentChatTranscriptResolver()
    ) {
        self.registry = registry
        self.resolver = resolver
        registry.onRecordChanged = { [weak self] record, previous in
            self?.handleRecordChange(record, previous: previous)
        }
        registry.onRecordRemoved = { [weak self] record in
            self?.handleRecordRemoval(record)
        }
    }

    /// Finishes sidebar observers. Shutdown is terminal; repeated calls and
    /// later ingress are ignored.
    func shutdown() {
        guard !didShutdown else { return }
        didShutdown = true
        registry.onRecordChanged = nil
        registry.onRecordRemoved = nil
        let observers = Array(sidebarChangeObservers.values)
        sidebarChangeObservers.removeAll()
        for continuation in observers {
            continuation.finish()
        }
    }

    /// A `(session, surface)` resume re-bind cmux authored during session
    /// restore, buffered until the service is live (restore can run before app
    /// setup assigns this service, so a direct call would be a silent no-op).
    private struct PendingResumeIntent {
        let sessionID: String
        let source: String
        let surfaceID: String?
        let workspaceID: String?
        let workingDirectory: String?
    }

    /// Resume re-binds recorded before ``start()`` wired the live instance.
    private static var pendingResumeIntents: [PendingResumeIntent] = []
    /// The started service, used to apply resume re-binds immediately once live.
    private static weak var liveInstance: AgentChatTranscriptService?
    static func isValidResumeSessionID(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Records, from cmux's own authority, that it is resuming `sessionID` onto
    /// `surfaceID` (see
    /// ``AgentChatSessionRegistry/noteResumeInitiated(sessionID:source:surfaceID:workspaceID:workingDirectory:)``).
    /// Static so the restore path need not hold a service reference: before the
    /// service starts (restore can run first) the intent is buffered and flushed
    /// in ``start()``; after, it applies immediately.
    static func recordResumeIntent(
        sessionID: String,
        source: String,
        surfaceID: String?,
        workspaceID: String?,
        workingDirectory: String?
    ) {
        guard isValidResumeSessionID(sessionID) else { return }
        if let live = liveInstance {
            live.noteResumeInitiated(
                sessionID: sessionID,
                source: source,
                surfaceID: surfaceID,
                workspaceID: workspaceID,
                workingDirectory: workingDirectory
            )
        } else {
            pendingResumeIntents.append(PendingResumeIntent(
                sessionID: sessionID,
                source: source,
                surfaceID: surfaceID,
                workspaceID: workspaceID,
                workingDirectory: workingDirectory
            ))
        }
    }

    /// Seeds the session registry from the on-disk hook stores. Call once at
    /// app startup. Hook events stay authoritative for state and transcripts;
    /// observe-floor scans later add live agent presence even before hooks fire.
    func start() {
        guard !didShutdown else { return }
        Self.liveInstance = self
        // Apply resume re-binds buffered before the service was wired. The seed
        // only creates records that don't already exist, so an intent applied
        // here is preserved (the seed skips it) and one applied after flips the
        // seeded `.ended` record to `.idle`: either order converges.
        let buffered = Self.pendingResumeIntents
        Self.pendingResumeIntents.removeAll()
        for intent in buffered {
            noteResumeInitiated(
                sessionID: intent.sessionID,
                source: intent.source,
                surfaceID: intent.surfaceID,
                workspaceID: intent.workspaceID,
                workingDirectory: intent.workingDirectory
            )
        }
        // Seeding reads+parses the hook-store JSON off the main actor; kick it
        // off and return. Live hook events also populate the registry, and the
        // seed converges within milliseconds.
        Task { [weak self] in await self?.registry.seedFromHookStores() }
    }

    /// Ingests one hook event (called from the socket dispatch path).
    ///
    /// - Parameter event: The hook event.
    func noteHookEvent(_ event: WorkstreamEvent) {
        guard !didShutdown else { return }
        registry.noteHookEvent(event)
    }

    /// Lists raw session records for callers that must validate live
    /// terminal bindings before exposing descriptors.
    ///
    /// - Parameter workspaceID: Workspace UUID string filter, or `nil`.
    /// - Returns: Matching records, most recent first.
    func sessionRecords(workspaceID: String?) -> [AgentChatSessionRecord] {
        registry.sessions(workspaceID: workspaceID)
    }

    /// cmux-authored resume re-bind (see
    /// ``AgentChatSessionRegistry/noteResumeInitiated(sessionID:source:surfaceID:workspaceID:workingDirectory:)``).
    /// Called from the session-restore path when cmux auto-resumes an agent, so
    /// the GUI reflects the live session immediately instead of waiting for a
    /// SessionStart hook the agent (codex) does not fire on resume.
    func noteResumeInitiated(
        sessionID: String,
        source: String,
        surfaceID: String?,
        workspaceID: String?,
        workingDirectory: String?
    ) {
        guard !didShutdown else { return }
        registry.noteResumeInitiated(
            sessionID: sessionID,
            source: source,
            surfaceID: surfaceID,
            workspaceID: workspaceID,
            workingDirectory: workingDirectory
        )
    }

    private func handleRecordChange(_ record: AgentChatSessionRecord, previous: AgentChatSessionRecord?) {
        let stateChanged = previous?.state != record.state
        let transcriptBecameAvailable = previous?.transcriptPath == nil && record.transcriptPath != nil
        let liveProjectionChanged = Self.sidebarProjectionChangedMeaningfully(previous: previous, current: record)
        let historyChanged = record.state == .ended && (stateChanged || transcriptBecameAvailable)
        publishSidebarChange(liveChanged: liveProjectionChanged, historyChanged: historyChanged)
    }

    private func handleRecordRemoval(_ record: AgentChatSessionRecord) {
        publishSidebarChange(liveChanged: true, historyChanged: false)
    }
}
