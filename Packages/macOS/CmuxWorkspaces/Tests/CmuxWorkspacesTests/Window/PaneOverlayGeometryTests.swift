import CoreGraphics
import Foundation
import Testing
import Bonsplit
@testable import CmuxWorkspaces

@Suite("PaneOverlayGeometry")
struct PaneOverlayGeometryTests {
    private func snapshot(
        container: PixelRect,
        panes: [(id: UUID, frame: PixelRect)]
    ) -> LayoutSnapshot {
        LayoutSnapshot(
            containerFrame: container,
            panes: panes.map {
                PaneGeometry(
                    paneId: $0.id.uuidString,
                    frame: $0.frame,
                    selectedTabId: nil,
                    tabIds: []
                )
            },
            focusedPaneId: nil,
            timestamp: 0
        )
    }

    @Test("content rect trims the top chrome and clamps height to zero")
    func contentRectTrims() {
        let geometry = PaneOverlayGeometry(topChromeHeight: 28)
        let rect = geometry.contentRect(CGRect(x: 10, y: 20, width: 100, height: 200))
        #expect(rect == CGRect(x: 10, y: 48, width: 100, height: 172))

        // A pane shorter than the chrome height keeps at least 1pt of content.
        let tiny = geometry.contentRect(CGRect(x: 0, y: 0, width: 50, height: 10))
        #expect(tiny == CGRect(x: 0, y: 9, width: 50, height: 1))
    }

    @Test("workspace-local overlay rect offsets by both container axes")
    func overlayRectWorkspaceLocal() {
        let paneId = UUID()
        let snap = snapshot(
            container: PixelRect(x: 5, y: 7, width: 300, height: 400),
            panes: [(paneId, PixelRect(x: 50, y: 100, width: 120, height: 240))]
        )
        let geometry = PaneOverlayGeometry(topChromeHeight: 28)
        let rect = geometry.overlayRect(layoutSnapshot: snap, paneId: PaneID(id: paneId))
        // offset: x -5, y -7; then top inset 28.
        #expect(rect == CGRect(x: 45, y: 93 + 28, width: 120, height: 240 - 28))
    }

    @Test("window-content overlay rect preserves the container x-offset")
    func windowOverlayRectKeepsX() {
        let paneId = UUID()
        let snap = snapshot(
            container: PixelRect(x: 5, y: 7, width: 300, height: 400),
            panes: [(paneId, PixelRect(x: 50, y: 100, width: 120, height: 240))]
        )
        let geometry = PaneOverlayGeometry(topChromeHeight: 28)
        let rect = geometry.windowOverlayRect(layoutSnapshot: snap, paneId: PaneID(id: paneId))
        // x is NOT offset; y offset by -7; top inset 28.
        #expect(rect == CGRect(x: 50, y: 93 + 28, width: 120, height: 240 - 28))
    }

    @Test("zoomed container ignores stale split geometry and trims tab chrome")
    func zoomedContainerUsesFullFrame() {
        let paneId = UUID()
        let snap = snapshot(
            container: PixelRect(x: 50, y: 90, width: 640, height: 400),
            panes: [(paneId, PixelRect(x: 50, y: 90, width: 300, height: 200))]
        )
        let geometry = PaneOverlayGeometry(topChromeHeight: 28)
        #expect(geometry.zoomedWindowOverlayRect(layoutSnapshot: snap) ==
            CGRect(x: 50, y: 28, width: 640, height: 372))
        #expect(geometry.zoomedWindowOverlayRect(layoutSnapshot: nil) == nil)
    }

    @Test("zoom uses visible container even when a hosted view is unavailable")
    func preferredRectZoomAndSplit() {
        let geometry = PaneOverlayGeometry(topChromeHeight: 28)
        let split = CGRect(x: 10, y: 20, width: 300, height: 200)
        let hosted = CGRect(x: 10, y: 20, width: 620, height: 360)
        let zoomed = CGRect(x: 10, y: 20, width: 640, height: 360)
        #expect(geometry.preferredWindowOverlayRect(
            exactRect: hosted, paneRect: split, isSplitZoomed: true,
            zoomedContainerRect: zoomed
        ) == zoomed)
        #expect(geometry.preferredWindowOverlayRect(
            exactRect: nil, paneRect: split, isSplitZoomed: true,
            zoomedContainerRect: zoomed
        ) == zoomed)
        #expect(geometry.preferredWindowOverlayRect(
            exactRect: hosted, paneRect: split, isSplitZoomed: true
        ) == nil)
        #expect(geometry.preferredWindowOverlayRect(exactRect: hosted, paneRect: split) == split)
        #expect(geometry.preferredWindowOverlayRect(
            exactRect: CGRect(x: 20, y: 30, width: 200, height: 100), paneRect: split
        ) == CGRect(x: 20, y: 30, width: 200, height: 100))
    }

    @Test("missing snapshot or pane yields nil")
    func missingYieldsNil() {
        let geometry = PaneOverlayGeometry(topChromeHeight: 28)
        #expect(geometry.overlayRect(layoutSnapshot: nil, paneId: PaneID()) == nil)
        let snap = snapshot(
            container: PixelRect(x: 0, y: 0, width: 100, height: 100),
            panes: []
        )
        #expect(geometry.overlayRect(layoutSnapshot: snap, paneId: PaneID()) == nil)
        #expect(geometry.overlayRect(layoutSnapshot: snap, paneId: nil) == nil)
    }

    @Test("effective snapshot prefers a renderable live snapshot")
    func effectiveSnapshotPrefersLive() {
        let geometry = PaneOverlayGeometry(topChromeHeight: 0)
        let renderable = snapshot(
            container: PixelRect(x: 0, y: 0, width: 100, height: 100),
            panes: [(UUID(), PixelRect(x: 0, y: 0, width: 50, height: 50))]
        )
        let degenerate = snapshot(
            container: PixelRect(x: 0, y: 0, width: 0, height: 0),
            panes: []
        )
        // Live renderable wins.
        #expect(geometry.effectiveSnapshot(cachedSnapshot: degenerate, liveSnapshot: renderable) == renderable)
        // Live degenerate falls back to renderable cache.
        #expect(geometry.effectiveSnapshot(cachedSnapshot: renderable, liveSnapshot: degenerate) == renderable)
        // Both degenerate: returns cached (non-nil) per the fallback order.
        #expect(geometry.effectiveSnapshot(cachedSnapshot: degenerate, liveSnapshot: degenerate) == degenerate)
        // Nil cache with degenerate live returns the degenerate live.
        #expect(geometry.effectiveSnapshot(cachedSnapshot: nil, liveSnapshot: degenerate) == degenerate)
    }

    @Test("hasRenderableGeometry requires a non-degenerate container and pane")
    func hasRenderableGeometry() {
        let renderable = snapshot(
            container: PixelRect(x: 0, y: 0, width: 100, height: 100),
            panes: [(UUID(), PixelRect(x: 0, y: 0, width: 50, height: 50))]
        )
        #expect(PaneOverlayGeometry.hasRenderableGeometry(renderable))

        let tinyContainer = snapshot(
            container: PixelRect(x: 0, y: 0, width: 1, height: 1),
            panes: [(UUID(), PixelRect(x: 0, y: 0, width: 50, height: 50))]
        )
        #expect(!PaneOverlayGeometry.hasRenderableGeometry(tinyContainer))

        let tinyPanes = snapshot(
            container: PixelRect(x: 0, y: 0, width: 100, height: 100),
            panes: [(UUID(), PixelRect(x: 0, y: 0, width: 1, height: 1))]
        )
        #expect(!PaneOverlayGeometry.hasRenderableGeometry(tinyPanes))
    }
}
