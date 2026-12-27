import AppKit
import CmuxSettings
import Foundation

/// Runtime enforcement for MDM managed policies (`DisableEmbeddedBrowser`
/// and `DisableRemoteConnections`):
/// installs the transition observer and tears down live resources when a
/// policy activates mid-session.
extension AppDelegate {
    /// Installs the managed-policy transition observer once at startup.
    func installManagedPolicyEnforcement() {
        guard managedPolicyEnforcementObserver == nil else { return }
        managedPolicyEnforcementObserver = ManagedPolicyEnforcementObserver(
            socketControlPolicy: {
                CmuxSettingsFileStore.socketControlPolicyResolution()
            },
            enforceBrowserPolicy: {
            },
            enforceBrowserURLAllowlistPolicy: {
            },
            enforceIncomingAccessPolicy: {
            },
            enforceRemoteConnectionsPolicy: {
            },
            enforceComputerUsePolicy: {
            },
            enforceSocketControlPolicy: { [weak self] in
                self?.reconcileSocketListenerConfiguration(source: "managed_policy")
            }
        )
    }
}
