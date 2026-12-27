import Foundation

/// A device-management policy cmux honors when an administrator forces it
/// through a macOS configuration profile (MDM "Custom Settings" payload).
///
/// The raw value is the preference key an administrator sets in the
/// ``ManagedDevicePolicy/releasePayloadDomain`` preference domain. Policy
/// keys are deliberately separate from the user-facing settings catalog:
/// a managed policy is tier-0 — it wins over environment variables, user
/// `UserDefaults`, `cmux.json` imports, and built-in defaults — and it can
/// never be changed from inside the app.
public enum ManagedDevicePolicyKey: String, CaseIterable, Sendable {
    /// Disables discovery of other account Macs in the My Devices surfaces.
    /// Incoming access to this Mac is controlled independently by
    /// ``disableIncomingDeviceAccess``.
    case disableDeviceDiscovery = "DisableDeviceDiscovery"

    /// Disables this Mac accepting incoming account-device sessions.
    /// Outbound discovery and control remain available unless separately denied.
    case disableIncomingDeviceAccess = "DisableIncomingDeviceAccess"

    /// Disables cmux-created remote connections: SSH, Mosh, remote tmux, and
    /// the remote registry, from every entry point (CLI, palette, menus,
    /// session restore, automation). Terminals on this Mac are unaffected,
    /// and a user's own `ssh` typed into a shell is out of scope by design.
    case disableRemoteConnections = "DisableRemoteConnections"

    /// Disables cmux-mediated file transfer: drag-and-drop and pasted-image
    /// uploads into remote terminals and the configured custom upload command. Local drops into local terminals still work,
    /// and a user's own `scp` in a shell is out of scope by design.
    case disableFileTransfer = "DisableFileTransfer"

    /// Disables cmux-managed Iroh networking: the host runtime, its relay
    /// traffic, and the client-side connectivity subscriber. Local terminal
    /// work is unaffected.
    case disableIrohNetworking = "DisableIrohNetworking"

    /// Disables analytics and crash reporting (PostHog, Sentry) and the remote
    /// feature-flag fetch, all of which carry the install's anonymous id off
    /// the Mac. Read once at launch, like the user opt-in it overrides.
    case disableTelemetry = "DisableTelemetry"

    /// Disables Sparkle: no scheduled or launch-time update checks and no
    /// downloads, and "Check for Updates…" explains the managed state. Read
    /// at launch; the fleet's MDM deploys app versions instead.
    case disableAutoUpdate = "DisableAutoUpdate"

    /// Disables the `webhook` action of automation rules, which posts event
    /// payloads with caller-supplied headers to any http(s) URL.
    case disableAutomationWebhooks = "DisableAutomationWebhooks"

    /// Disables Computer Use: agent launches never receive the tools, the
    /// helper stops, and the Settings toggle locks.
    case disableComputerUse = "DisableComputerUse"

    /// Disables interpreted custom sidebars from `~/.config/cmux/sidebars`
    /// (user- or agent-authored code that can dispatch `cmux(...)` commands).
    case disableCustomSidebars = "DisableCustomSidebars"

    /// Disables uploading local AI credentials (Claude/Codex OAuth tokens,
    /// Anthropic/OpenAI API keys) to the cmux tenant: `aiAccounts.upload` and
    /// the coderouter upstream-account writes.
    case disableAICredentialUpload = "DisableAICredentialUpload"

    /// Forces the local automation socket to a restrictive access mode. The
    /// only valid profile values are the strings `cmuxOnly` and `off`;
    /// malformed or broader values fail closed to `off`.
    case socketControlMode = "SocketControlMode"
}
