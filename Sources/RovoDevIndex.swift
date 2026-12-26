import CMUXAgentLaunch
import Foundation

extension SessionIndexStore {
    nonisolated static func loadRovoDevEntries(
        needle: String,
        cwdFilter: String?,
        offset: Int,
        limit: Int,
        errorBag: ErrorBag,
        sessionsRoot: String = RovoDevIndex.defaultSessionsRoot()
    ) -> [SessionEntry] {
        let result = RovoDevIndex.loadSessions(
            needle: needle,
            cwdFilter: cwdFilter,
            offset: offset,
            limit: limit,
            sessionsRoot: sessionsRoot
        )
        for error in result.errors {
            errorBag.addSafe(diagnostic: "Rovo Dev index failure: \(error)")
        }
        return result.sessions.map { session in
            SessionEntry(
                id: "rovodev:" + session.sessionId,
                agent: .rovodev,
                sessionId: session.sessionId,
                title: session.title,
                cwd: session.workspacePath,
                gitBranch: nil,
                pullRequest: nil,
                modified: session.modified,
                fileURL: session.sessionContextURL,
                specifics: .rovodev
            )
        }
    }

}
