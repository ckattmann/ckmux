import Foundation

/// Persisted state shared by every Bonsplit-backed session container.
///
/// Workspaces embed their main split state directly in `SessionWorkspaceSnapshot` for
/// historical compatibility. Docks use this envelope so their layout and their existing
/// terminal/browser panel codecs travel together as one optional restore unit.
struct SessionSplitContainerSnapshot: Codable, Sendable {
    var focusedPanelId: UUID?
    var layout: SessionWorkspaceLayoutSnapshot
    var panels: [SessionPanelSnapshot]
    /// Original workspace ownership for panels transferred into this container.
    /// Absent for panels created directly in the container and for legacy snapshots.
    var sourceWorkspaceIdsByPanelId: [UUID: UUID]? = nil
}

private struct SessionPanelSnapshotElement: Decodable {
    let panel: SessionPanelSnapshot?

    private enum CodingKeys: String, CodingKey {
        case type
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if (try? container.decode(String.self, forKey: .type)) != nil,
           (try? container.decode(PanelType.self, forKey: .type)) == nil {
            panel = nil
        } else {
            panel = try SessionPanelSnapshot(from: decoder)
        }
    }
}

extension KeyedDecodingContainer {
    /// Skips panels whose kind this build does not know instead of failing the whole snapshot.
    func decode(_ type: [SessionPanelSnapshot].Type, forKey key: Key) throws -> [SessionPanelSnapshot] {
        try decode([SessionPanelSnapshotElement].self, forKey: key).compactMap(\.panel)
    }
}
