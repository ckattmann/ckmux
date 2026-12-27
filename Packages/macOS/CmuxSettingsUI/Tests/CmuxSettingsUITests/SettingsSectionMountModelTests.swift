import SwiftUI
import Testing
@testable import CmuxSettingsUI

/// Progressive section mounting for the settings window
/// (https://github.com/manaflow-ai/cmux/issues/12134): one section in the
/// first pass, one more per appearance, navigation mounts on demand.
@MainActor
@Suite("SettingsSectionMountModel")
struct SettingsSectionMountModelTests {
    private let order: [SettingsSectionID] = [.themes, .app, .terminal, .automation, .reset]

    @Test func displayOrderGivesEverySectionASlot() {
        let slots = Set(SettingsSectionMountModel.displayOrder)
        #expect(slots.count == SettingsSectionMountModel.displayOrder.count)
        #expect(slots == Set(SettingsSectionID.allCases))
        #expect(SettingsSectionMountModel.hostSection(for: .keyboardShortcuts) == .keyboardShortcuts)
    }

    @Test func firstPassMountsOnlyTheInitialSection() {
        let model = SettingsSectionMountModel(initial: .terminal, order: order)
        #expect(model.mounted == [.terminal])
        #expect(model.isMounted(.terminal))
        #expect(!model.isMounted(.themes))
        #expect(!model.isComplete)
    }

    @Test func eachAppearanceMountsExactlyOneMoreSectionInDisplayOrder() {
        let model = SettingsSectionMountModel(initial: .terminal, order: order)
        var mountedInOrder: [SettingsSectionID] = []
        var current: SettingsSectionID? = .terminal
        while let section = current {
            current = model.sectionDidAppear(section)
            if let current { mountedInOrder.append(current) }
        }
        #expect(mountedInOrder == [.themes, .app, .automation, .reset])
        #expect(model.isComplete)
        #expect(model.mounted == Set(order))
        #expect(model.sectionDidAppear(.reset) == nil)
    }

    @Test func appearanceOfASectionThatIsNotTheChainHeadDoesNotAdvance() {
        let model = SettingsSectionMountModel(initial: .themes, order: order)
        // Navigation mounts .automation out of band; its appearance must not
        // start a second chain (two sections per turn).
        #expect(model.ensureMounted(.automation) == false)
        #expect(model.sectionDidAppear(.automation) == nil)
        #expect(model.mounted == [.themes, .automation])
        #expect(model.sectionDidAppear(.themes) == .app)
        #expect(model.sectionDidAppear(.app) == .terminal)
        // .automation is already mounted, so the chain skips it.
        #expect(model.sectionDidAppear(.terminal) == .reset)
        // Everything is mounted, but the last mount is still under
        // construction until it appears.
        #expect(!model.isComplete)
        #expect(model.sectionDidAppear(.reset) == nil)
        #expect(model.isComplete)
    }

    @Test func ensureMountedReportsAlreadyMountedSections() {
        let model = SettingsSectionMountModel(initial: .themes, order: order)
        #expect(model.ensureMounted(.themes))
        #expect(model.ensureMounted(.reset) == false)
        #expect(model.ensureMounted(.reset))
    }

    @Test func sectionsOutsideTheOrderCountAsMounted() {
        let model = SettingsSectionMountModel(initial: .themes, order: [.themes, .app])
        #expect(model.isMounted(.sleepyMode))
        #expect(model.ensureMounted(.sleepyMode))
        #expect(model.mounted == [.themes])
    }

    @Test func initialSectionOutsideTheOrderFallsBackToTheFirstSlot() {
        let model = SettingsSectionMountModel(initial: .sleepyMode, order: [.themes, .app])
        #expect(model.mounted == [.themes])
        #expect(model.sectionDidAppear(.themes) == .app)
    }

    @Test func completionWaitsForTheFinalSectionToAppear() {
        let model = SettingsSectionMountModel(initial: .themes, order: [.themes, .app])
        #expect(!model.isComplete)
        #expect(model.sectionDidAppear(.themes) == .app)
        #expect(model.mounted == Set([.themes, .app]))
        #expect(!model.isComplete, "the App section is mounted but has not appeared yet")
        #expect(model.sectionDidAppear(.app) == nil)
        #expect(model.isComplete)
    }

    @Test func deferredScrollIsOwedToItsSectionOnly() {
        let model = SettingsSectionMountModel(initial: .themes, order: order)
        let target = SettingsSectionScrollTarget(
            section: .automation, anchorID: "section:automation", anchor: .top, generation: 3
        )
        model.deferScroll(target)
        #expect(model.takeDeferredScroll(for: .app) == nil)
        #expect(model.takeDeferredScroll(for: .automation) == target)
        #expect(model.takeDeferredScroll(for: .automation) == nil)
        model.deferScroll(target)
        model.cancelDeferredScroll()
        #expect(model.deferredScroll == nil)
    }

    @Test func pinnedScrollTracksTheLatestNavigation() {
        let model = SettingsSectionMountModel(initial: .themes, order: order)
        let first = SettingsSectionScrollTarget(section: .reset, anchorID: "section:reset", anchor: .top, generation: 1)
        let second = SettingsSectionScrollTarget(section: .app, anchorID: "row:app", anchor: .center, generation: 2)
        model.pin(first)
        model.pin(second)
        #expect(model.pinnedScroll == second)
    }
}
