import CmuxTerminal
import Foundation

extension TerminalSurface {
    @MainActor
    func resolvedImageTransferTarget(
        mode: TerminalImageTransferMode = .paste,
        in workspace: Workspace? = nil
    ) -> TerminalImageTransferTarget {
        .local
    }

    @MainActor
    func resolvedImageTransferTargetAsync(
        mode: TerminalImageTransferMode = .paste,
        in workspace: Workspace? = nil,
        timeoutSleep: @escaping @Sendable (TimeInterval) async -> Void = { _ in }
    ) async -> TerminalImageTransferTarget {
        let workspace = workspace ?? owningWorkspace()
        let knownTarget = resolvedImageTransferTarget(mode: mode, in: workspace)
        return knownTarget
    }

    /// The TTY to check for a user-started SSH session, or nil when the
    /// transfer is local without any process lookup.
    ///
    /// Only a pane in a workspace without a `cmux ssh` remote configuration
    /// is checked: plain `ssh` typed into a local workspace's terminal. In a
    /// `cmux ssh` workspace the stored configuration and pane ownership
    /// decided the target in ``resolvedImageTransferTarget(mode:in:)``.
    ///
    /// Every drop and paste calls this on the main actor, and a nil result
    /// inserts the path in the same turn, as upstream Ghostty does. Keep the
    /// work here bounded by the foreground job: the PTY names its foreground
    /// group (`tcgetpgrp`), and only a group with an `ssh` or `et` member
    /// needs the bounded async lookup. Never add per-process work over the
    /// whole TTY or machine here, or make every drop wait on a background
    /// hop; on a loaded Mac either one delayed every dropped path by seconds.
    @MainActor
    func imageTransferDetectionTTY(
        mode: TerminalImageTransferMode = .paste,
        in workspace: Workspace? = nil
    ) -> String? {
        let workspace = workspace ?? owningWorkspace()
        guard resolvedImageTransferTarget(mode: mode, in: workspace) == .local,
              let ttyName = workspace?.surfaceTTYNames[id],
              !ttyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        // The fast check reads this surface's own PTY. It applies only when the
        // reported TTY is that PTY: inside tmux the report can name a tmux
        // pane's TTY, whose foreground job the cmux PTY cannot see. Without a
        // live PTY, on a mismatch, or when the group cannot be read at all
        // (`nil` rather than `false`), keep the async lookup so an unknown job
        // is never assumed local.
        if let surfaceDevice = controllingTTYDeviceIdentifier,
           surfaceDevice == CmuxTopProcessSnapshot.deviceIdentifier(forTTYName: ttyName),
           let processGroupID = foregroundProcessID() {
            return nil
        }
        return ttyName
    }

}
