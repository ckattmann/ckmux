import Foundation

/// A base keymap for people coming from another terminal, like Zed's base
/// keymap picker.
///
/// A preset is a list of `shortcuts.bindings` overrides. Every override
/// differs from the cmux default, so the ``cmux`` preset has none and choosing
/// it removes the overrides another preset wrote. Presets map only actions
/// cmux has; a terminal's shortcut that already matches cmux (for example
/// iTerm2's Cmd-Shift-Return and Cmd-T)
/// needs no override.
public enum ShortcutKeymapPreset: String, CaseIterable, Sendable {
    /// cmux's built-in shortcuts.
    case cmux
    /// iTerm2's defaults: Cmd-1…9 selects tabs, Cmd-Opt-1…9 selects windows,
    /// and Cmd-Shift-C enters copy mode.
    case iTerm2 = "iterm2"
    /// Terminal.app's defaults: Cmd-Opt-W closes other tabs and Cmd-Shift-I
    /// edits the tab title.
    case terminal
    /// tmux's default `ctrl+b` prefix, with tmux windows mapped to cmux
    /// workspaces and tmux panes to cmux panes.
    case tmux

    /// The `shortcuts.bindings` values this preset writes, keyed by action.
    ///
    /// Values use the hand-editable `cmux.json` forms so the file stays
    /// readable after a preset is applied.
    public var overrides: [ShortcutAction: ShortcutKeymapBinding] {
        switch self {
        case .cmux:
            return [:]
        case .iTerm2:
            return [
                .selectSurfaceByNumber: .stroke("cmd+1"),
                .selectWorkspaceByNumber: .stroke("cmd+opt+1"),
                .toggleTerminalCopyMode: .stroke("cmd+shift+c"),
                .focusTextBoxInput: .stroke("cmd+shift+m"),
                .showAllTerminals: .unbound,
            ]
        case .terminal:
            return [
                .closeOtherTabsInPane: .stroke("cmd+opt+w"),
                .renameTab: .stroke("cmd+shift+i"),
                .agentInbox: .unbound,
            ]
        case .tmux:
            let prefix = "ctrl+b"
            return [
                .newTab: .chord(prefix, "c"),
                .closeTab: .chord(prefix, "x"),
                .closeWorkspace: .chord(prefix, "shift+7"),
                .nextSidebarTab: .chord(prefix, "n"),
                .prevSidebarTab: .chord(prefix, "p"),
                .selectWorkspaceByNumber: .chord(prefix, "1"),
                .renameWorkspace: .chord(prefix, ","),
                .goToWorkspace: .chord(prefix, "w"),
                .toggleTerminalCopyMode: .chord(prefix, "["),
            ]
        }
    }
}
