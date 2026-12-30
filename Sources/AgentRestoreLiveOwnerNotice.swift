import CMUXAgentLaunch
import Foundation

/// Renders the terminal-visible explanation for a suppressed duplicate restore.
struct AgentRestoreLiveOwnerNotice: Sendable {
    let processID: Int

    func startupInput(dialect: TerminalStartupShellDialect) -> String {
        let format = String(
            localized: "agentRestore.liveOwner.notice",
            defaultValue: "This agent session is already running in process %1$lld. cmux did not start another copy. To take it over here, stop process %1$lld, then run 'cmux restore --surface' again."
        )
        let message = String(
            format: format,
            // A PID is a shell-facing identifier, not localized prose. Keep
            // grouping separators out so the value remains one unambiguous
            // numeric token in every locale.
            locale: Locale(identifier: "en_US_POSIX"),
            Int64(processID)
        )
        return startupInput(message: message, dialect: dialect)
    }

    /// Renders an already-localized message for shell-boundary tests.
    func startupInput(
        message: String,
        dialect: TerminalStartupShellDialect
    ) -> String {
        AgentRestoreNoticeInput(message: message).startupInput(dialect: dialect)
    }
}

/// Builds an attach-only startup input for a session whose writer already lives.
/// This never emits a resume verb, so restoring a live owner cannot create a
/// second agent writer.
enum AgentRestoreAttachCommand {
    /// Plans one attach-only startup for either deferred restore owner.
    static func startupInput(
        liveOwner: LiveAgentSessionOwner,
        restorableAgent: SessionRestorableAgentSnapshot?,
        resumeBinding: SurfaceResumeBindingSnapshot?,
        workingDirectory: String?,
        dialect: TerminalStartupShellDialect = .loginShell
    ) -> String? {
        startupInput(
            kind: liveOwner.kind,
            sessionID: liveOwner.sessionID,
            launchCommand: restorableAgent?.launchCommand ?? resumeBinding?.launchCommand,
            workingDirectory: workingDirectory,
            dialect: dialect
        )
    }

    static func startupInput(
        kind: String,
        sessionID: String,
        launchCommand: AgentLaunchCommandSnapshot?,
        workingDirectory: String?,
        dialect: TerminalStartupShellDialect = .loginShell
    ) -> String? {
        guard kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "claude",
              let command = claudeAttachCommand(sessionID: sessionID, launchCommand: launchCommand) else {
            return nil
        }
        return typedInput(
            command: TerminalStartupWorkingDirectoryPrefix.prefix(
                command,
                workingDirectory: workingDirectory
            ),
            dialect: dialect
        )
    }

    private static func claudeAttachCommand(
        sessionID: String,
        launchCommand: AgentLaunchCommandSnapshot?
    ) -> String? {
        let session = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !session.isEmpty else { return nil }
        return ClaudeBackgroundSessionAttach.attachArguments(
            target: session,
            launchArguments: launchCommand?.arguments ?? [],
            launcher: launchCommand?.launcher
        )
        .map(TerminalStartupShellQuoting.singleQuoted)
        .joined(separator: " ")
    }

    /// Reattaches a Claude Code background session the daemon still hosts.
    ///
    /// The attach runs through `/usr/bin/env` so the captured config directory
    /// and routing keys reach the same daemon in every shell dialect.
    static func claudeBackgroundStartupInput(
        _ plan: ClaudeBackgroundAttachPlan,
        dialect: TerminalStartupShellDialect = .loginShell
    ) -> String {
        let assignments = plan.environment
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
        let words = (assignments.isEmpty ? [] : ["/usr/bin/env"] + assignments) + plan.arguments
        // The leading space keeps the typed command (config dir, routing URL)
        // out of shell history under HISTCONTROL=ignorespace / HIST_IGNORE_SPACE.
        return " " + typedInput(
            command: words.map(TerminalStartupShellQuoting.singleQuoted).joined(separator: " "),
            dialect: dialect
        )
    }

    private static func typedInput(
        command: String,
        dialect: TerminalStartupShellDialect
    ) -> String {
        TerminalStartupTypedShellCommand(dialect: dialect).typedInput(posixCommand: command) + "\n"
    }
}
