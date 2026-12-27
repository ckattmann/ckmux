import CmuxSettings
import Foundation

/// Grants local feature-flag overrides from the installed app identity.
/// Display names, environment variables and persisted defaults cannot grant it.
struct CmuxFeatureFlagOverrideCapability: Equatable, Sendable {
    let allowsLocalOverride: Bool
    let isDebugBuild: Bool
    let isTaggedDebugArtifact: Bool

    init(bundle: Bundle = .main) {
        #if DEBUG
        self.init(bundleIdentifier: bundle.bundleIdentifier, isDebugBuild: true)
        #else
        self.init(bundleIdentifier: bundle.bundleIdentifier, isDebugBuild: false)
        #endif
    }

    init(bundleIdentifier: String?, isDebugBuild: Bool) {
        self.isDebugBuild = isDebugBuild
        // Only the shipping Nightly identity grants the exception in Release.
        // Debug also requires a debug bundle, so stable/staging identities fail closed.
        let debugID = SocketPathMarkerFiles.defaultBaseDebugBundleIdentifier
        isTaggedDebugArtifact = isDebugBuild && bundleIdentifier?.hasPrefix(debugID + ".") == true
        allowsLocalOverride = bundleIdentifier == SocketPathMarkerFiles.nightlyBundleIdentifier
            || (isDebugBuild && (bundleIdentifier == debugID
                || bundleIdentifier?.hasPrefix(debugID + ".") == true))
    }

    func policy(for definition: CmuxFeatureFlagDefinition) -> CmuxFeatureFlagOverridePolicy {
        return allowsLocalOverride ? .localFirst : .disabled
    }
}
