import Foundation

/// `cmux agent messages [on|off|status] [<target>] [--workspace]`: turns agent
/// messages off or on for one surface or workspace through
/// `agent.message.settings`. The app-wide switch is `agentMessages.enabled`.
extension CMUXCLI {
    static var agentMessagesHelp: String {
        String(localized: "cli.help.agentMessages", defaultValue: """
        Usage: cmux agent messages [on|off|status] [<target>] [--workspace] [--json]

        Turn agent messages off or on for one agent, or show whether it gets
        them. Turning messages off for an agent refuses new messages to it and
        marks the ones already queued for it as failed.

        <target> is resolved like cmux agent message: a workspace or surface id
        or ref, or a workspace title. Without one, the command applies to the
        surface it runs in. --workspace applies to every surface in the
        workspace instead.

        Without --workspace, a workspace target means the one agent surface it
        resolves to now. That surface stays off even if a different surface
        becomes the workspace's agent later.

        To turn agent messages off everywhere, set agentMessages.enabled to
        false in ~/.config/cmux/cmux.json or turn off Settings > Automation >
        Agent Messages.

        Examples:
          cmux agent messages off
          cmux agent messages on workspace:3
          cmux agent messages off --workspace cmux-remote-status
        """)
    }

    /// Per-verb help for `cmux agent <verb> --help`, or `nil` for verbs that
    /// use the `cmux agent` family text.
    static func agentSubcommandHelp(_ verb: String?) -> String? {
        switch verb?.lowercased() {
        case "message", "msg": return agentMessageHelp
        case "inbox": return agentInboxHelp
        case "messages": return agentMessagesHelp
        default: return nil
        }
    }
}
