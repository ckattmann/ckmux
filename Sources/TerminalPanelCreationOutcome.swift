import Foundation

/// Outcome of a terminal surface creation request.
enum TerminalPanelCreationOutcome {
    /// A panel was created.
    case created(TerminalPanel)
    /// Nothing was created or routed.
    case failed

    /// The created panel, or `nil` for `.failed`.
    /// Convenience for callers that only need the nil-vs-panel distinction
    /// (e.g. the `newTerminalSurface` wrappers).
    var panel: TerminalPanel? {
        if case .created(let p) = self { return p }
        return nil
    }
}
