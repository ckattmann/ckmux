import Testing
@testable import CmuxSettingsUI

@Suite("SettingsSectionID")
struct SettingsSectionIDTests {
    @Test func everyCaseHasNonEmptyTitleAndSymbol() {
        for section in SettingsSectionID.allCases {
            #expect(!section.title.isEmpty)
            #expect(!section.symbolName.isEmpty)
        }
    }

    @Test func titlesAreUnique() {
        let titles = SettingsSectionID.allCases.map(\.title)
        #expect(titles.count == Set(titles).count)
    }

    @Test(arguments: SettingsSectionID.allCases)
    func missingAnchorLandsOnTheRequestedSectionHeader(section: SettingsSectionID) {
        let destination = section.navigationDestination(providedAnchor: nil)
        #expect(destination.section == section)
        #expect(destination.anchorID == "section:\(section.rawValue)")
    }

    @Test(arguments: [
        (SettingsSectionID.keyboardShortcuts, "setting:keyboardShortcuts:shortcuts"),
        (.automation, "setting:automation:workspace-auto-naming"),
        (.automation, "section:automation")
    ])
    func rowAnchorsArePreserved(section: SettingsSectionID, anchor: String) {
        let destination = section.navigationDestination(providedAnchor: anchor)
        #expect(destination.section == section)
        #expect(destination.anchorID == anchor)
    }

    @Test func notificationUserInfoResolvesTargetAndAnchor() throws {
        let destination = try #require(SettingsSectionID.navigationDestination(userInfo: ["target": "automation", "anchor": "setting:automation:workspace-auto-naming"]))
        #expect(destination.section == .automation)
        #expect(destination.anchorID == "setting:automation:workspace-auto-naming")
        let headerOnly = try #require(SettingsSectionID.navigationDestination(userInfo: ["target": "automation"]))
        #expect(headerOnly.section == .automation)
        #expect(headerOnly.anchorID == "section:automation")
        #expect(SettingsSectionID.navigationDestination(userInfo: ["target": "notASection"]) == nil)
        #expect(SettingsSectionID.navigationDestination(userInfo: nil) == nil)
    }
}
