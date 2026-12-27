public import Foundation
public import GhosttyKit

// MARK: - Grid export

extension TerminalSurface {
    /// Exports the surface grid as a render frame (optionally filtered to
    /// changed rows). A `.screen` anchor exports the active area independent
    /// of this surface's scroll position.
    @MainActor
    public func mobileRenderGridFrame(
        stateSeq: UInt64,
        renderEpoch: String = "",
        renderRevision: UInt64 = 0,
        full: Bool = true,
        changedRows: Set<Int>? = nil,
        scrollbackLines: Int = 0,
        includeTheme: Bool = true,
        anchor: MobileTerminalRenderGridFrame.Anchor = .viewport
    ) -> (frame: MobileTerminalRenderGridFrame, rows: [String])? {
        guard let surface = liveSurfaceForGhosttyAccess(reason: "mobileRenderGrid") else { return nil }
        let surfaceID = id.uuidString
        let exported = surfaceID.withCString { ptr in
            ghostty_surface_render_grid_json_v2(
                surface,
                ptr,
                UInt(surfaceID.utf8.count),
                stateSeq,
                UInt(max(0, scrollbackLines)),
                includeTheme,
                anchor == .screen
            )
        }
        defer { ghostty_string_free(exported) }
        guard let ptr = exported.ptr, exported.len > 0 else { return nil }

        let data = Data(bytes: ptr, count: Int(exported.len))
        guard var fullFrame = try? JSONDecoder().decode(MobileTerminalRenderGridFrame.self, from: data) else {
            return nil
        }
        fullFrame.renderEpoch = renderEpoch
        fullFrame.renderRevision = renderRevision
        if fullFrame.modes.contains(where: { !$0.ansi && $0.code == 5 && $0.on }) {
            let foreground = fullFrame.terminalForeground
            fullFrame.terminalForeground = fullFrame.terminalBackground
            fullFrame.terminalBackground = foreground
        }
        let frame: MobileTerminalRenderGridFrame
        if full, changedRows == nil {
            frame = fullFrame
        } else {
            let includedRows = changedRows ?? Set(0..<fullFrame.rows)
            guard let filtered = try? fullFrame.filteredRows(includedRows, full: full) else {
                return nil
            }
            frame = filtered
        }
        return (frame, frame.plainRows())
    }
}
