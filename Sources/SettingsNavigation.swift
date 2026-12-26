import SwiftUI

enum SettingsNavigationTarget: String, CaseIterable, Identifiable {
    case app
    case themes
    case terminal
    case textBox
    case sleepyMode
    case sidebarAppearance
    case customSidebars
    case betaFeatures
    case automation
    case computerUse
    case browser
    case browserImport
    case globalHotkey
    case keyboardShortcuts
    case workspaceColors
    case settingsJSON
    case reset

    var id: Self { self }

    var title: String {
        switch self {
        case .app:
            return String(localized: "settings.section.app", defaultValue: "App")
        case .themes:
            return String(localized: "settings.section.themes", defaultValue: "Themes")
        case .terminal:
            return String(localized: "settings.section.terminal", defaultValue: "Terminal")
        case .textBox:
            return String(localized: "settings.section.textBox", defaultValue: "TextBox")
        case .sleepyMode:
            return String(localized: "settings.section.sleepyMode", defaultValue: "Sleepy Mode")
        case .workspaceColors:
            return String(localized: "settings.section.workspaceColors", defaultValue: "Workspace Colors")
        case .sidebarAppearance:
            return String(localized: "settings.section.sidebarAppearance", defaultValue: "Sidebar")
        case .customSidebars:
            return String(localized: "settings.section.customSidebars", defaultValue: "Custom Sidebars")
        case .betaFeatures:
            return String(localized: "settings.section.betaFeatures", defaultValue: "Beta Features")
        case .automation:
            return String(localized: "settings.section.automation", defaultValue: "Automation")
        case .computerUse:
            return String(localized: "settings.section.computerUse", defaultValue: "cmux Computer Use")
        case .browser:
            return String(localized: "settings.section.browser", defaultValue: "Browser")
        case .browserImport:
            return String(localized: "settings.browser.import", defaultValue: "Import Browser Data")
        case .globalHotkey:
            return String(localized: "settings.section.globalHotkey", defaultValue: "Global Hotkey")
        case .keyboardShortcuts:
            return String(localized: "settings.section.keyboardShortcuts", defaultValue: "Keyboard Shortcuts")
        case .settingsJSON:
            return String(localized: "settings.section.settingsJSON", defaultValue: "cmux.json")
        case .reset:
            return String(localized: "settings.section.reset", defaultValue: "Reset")
        }
    }

    var symbolName: String {
        switch self {
        case .app:
            return "gearshape"
        case .themes:
            return "paintbrush"
        case .terminal:
            return "terminal"
        case .textBox:
            return "textformat"
        case .sleepyMode:
            return "moon.zzz"
        case .workspaceColors:
            return "paintpalette"
        case .sidebarAppearance:
            return "sidebar.left"
        case .customSidebars:
            return "sidebar.squares.left"
        case .betaFeatures:
            return "exclamationmark.triangle"
        case .automation:
            return "wand.and.sparkles"
        case .computerUse:
            return "cursorarrow.rays"
        case .browser:
            return "globe"
        case .browserImport:
            return "square.and.arrow.down"
        case .globalHotkey:
            return "keyboard.badge.ellipsis"
        case .keyboardShortcuts:
            return "keyboard"
        case .settingsJSON:
            return "doc.text"
        case .reset:
            return "arrow.counterclockwise"
        }
    }

    var searchText: String {
        switch self {
        case .app:
            return "\(title) language workspace notifications menu bar telemetry default terminal"
        case .themes:
            return "\(title) theme themes color scheme palette ghostty terminal colors appearance light dark accent browser"
        case .terminal:
            return "\(title) scrollbar auto resume restore reopen relaunch quit sessions agents claude codex opencode rovodev hibernation idle suspend commands approvals prefixes toggle"
        case .textBox:
            return "\(title) textbox text box rich input prompt new terminal workspace split tab focus height"
        case .sleepyMode:
            return "\(title) sleepy mode screensaver caffeinate keep awake lock touch id battery wifi clock mascot theme glow pixel"
        case .workspaceColors:
            return "\(title) palette tabs"
        case .sidebarAppearance:
            return "\(title) sidebar details branches badges material terminal background"
        case .customSidebars:
            return "\(title) custom sidebars vibe swift json interpreted renderer in-process remote worker isolated"
        case .betaFeatures:
            return "\(title) beta experimental unstable feed right sidebar"
        case .automation:
            return "\(title) socket integrations hooks ports claude cursor gemini kiro naming auto naming workspace tabs"
        case .computerUse:
            return "\(title) computer use cua accessibility screen recording permissions cursor mcp agents driver menu bar onboarding"
        case .browser:
            return "\(title) search engine links history"
        case .browserImport:
            return "\(title) browser import data bookmarks history cookies"
        case .globalHotkey:
            return "\(title) system wide shortcut"
        case .keyboardShortcuts:
            return "\(title) keybindings commands chords"
        case .settingsJSON:
            return "\(title) config file preferences editor documentation schema jsonc reload"
        case .reset:
            return "\(title) defaults"
        }
    }
}

enum SettingsNavigationRequest {
    static let notificationName = Notification.Name("cmux.settings.navigate")
    private static let targetKey = "target"
    private static let anchorKey = "anchor"
    private static let highlightKey = "highlight"

    static func post(_ target: SettingsNavigationTarget, anchorID: String? = nil, highlight: Bool = false) {
        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: [
                targetKey: target.rawValue,
                anchorKey: anchorID ?? SettingsSearchIndex.sectionID(for: target),
                highlightKey: highlight
            ]
        )
    }
}

enum SettingsSearchEntryKind {
    case section
    case setting
}

struct SettingsSearchEntry: Identifiable {
    let id: String
    let kind: SettingsSearchEntryKind
    let target: SettingsNavigationTarget
    let title: String
    let subtitle: String?
    let symbolName: String
    let normalizedSearchText: String
    let normalizedSearchWords: [String]
    let normalizedSearchWordSet: Set<String>

    init(
        id: String,
        kind: SettingsSearchEntryKind,
        target: SettingsNavigationTarget,
        title: String,
        subtitle: String?,
        symbolName: String,
        searchText: String
    ) {
        self.id = id
        self.kind = kind
        self.target = target
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        let normalizedSearchText = SettingsSearchIndex.normalized("\(title) \(subtitle ?? "") \(searchText)")
        self.normalizedSearchText = normalizedSearchText
        self.normalizedSearchWords = SettingsSearchIndex.normalizedTokens(for: normalizedSearchText)
        self.normalizedSearchWordSet = Set(normalizedSearchWords)
    }
}
