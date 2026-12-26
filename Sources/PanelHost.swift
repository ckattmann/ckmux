import Foundation

/// Identifies the split container that owns a panel.
enum PanelHost: Equatable, Hashable, Sendable {
    case workspace(UUID)
    case workspaceDock(UUID)
    case windowDock(UUID)
}
