import CmuxCommandPalette
import CmuxSettings

extension KeyboardShortcutSettings.Action {
    var allowsBareFirstStroke: Bool {
        switch self {
        case .diffViewerScrollDown,
             .diffViewerScrollUp,
             .diffViewerScrollHalfPageDown,
             .diffViewerScrollHalfPageUp,
             .diffViewerScrollDownEmacs,
             .diffViewerScrollUpEmacs,
             .diffViewerScrollToBottom,
             .diffViewerScrollToTop,
             .diffViewerOpenFileSearch,
             .fileExplorerOpenSelection,
             .fileExplorerOpenSelectionFinderAlias:
            return true
        default:
            return false
        }
    }

    var isBrowserContentShortcut: Bool {
        switch self {
        case .diffViewerScrollDown,
             .diffViewerScrollUp,
             .diffViewerScrollHalfPageDown,
             .diffViewerScrollHalfPageUp,
             .diffViewerScrollDownEmacs,
             .diffViewerScrollUpEmacs,
             .diffViewerScrollToBottom,
             .diffViewerScrollToTop,
             .diffViewerOpenFileSearch:
            return true
        default:
            return false
        }
    }

    enum ShortcutContext: Equatable {
        case application
        case commandPaletteVisible
        case nonBrowserPanel
        case outsideBrowserPanel
        case browserPanel
        case viewerPanel
        case browserOrFilePreviewTextEditor
        case filePreviewTextEditor
        case markdownPanel
        case simulatorPanel
        case rightSidebarFocus
        case canvasLayout
        case canvasLayoutOutsideFocusedContent

        var forwardsMenuEquivalentToFocusedTerminal: Bool {
            switch self {
            case .browserPanel, .browserOrFilePreviewTextEditor:
                return true
            default:
                return false
            }
        }

        /// Evaluates this built-in scope against the current focused content.
        func isAvailable(
            focusedBrowserPanel: Bool,
            focusedMarkdownPanel: Bool,
            focusedSimulatorPanel: Bool = false,
            focusedFilePreviewTextEditor: Bool = false,
            rightSidebarFocused: Bool,
            workspaceCanvasLayout: Bool = false
        ) -> Bool {
            switch self {
            case .application: return true
            case .commandPaletteVisible: return false
            case .nonBrowserPanel: return !focusedBrowserPanel && !rightSidebarFocused
            case .outsideBrowserPanel: return !focusedBrowserPanel
            case .browserPanel: return focusedBrowserPanel
            case .viewerPanel: return focusedBrowserPanel || focusedMarkdownPanel
            case .browserOrFilePreviewTextEditor: return focusedBrowserPanel || focusedFilePreviewTextEditor
            case .filePreviewTextEditor: return focusedFilePreviewTextEditor
            case .markdownPanel: return focusedMarkdownPanel
            case .simulatorPanel: return focusedSimulatorPanel
            case .rightSidebarFocus: return rightSidebarFocused
            case .canvasLayout: return workspaceCanvasLayout
            case .canvasLayoutOutsideFocusedContent:
                return workspaceCanvasLayout
                    && !focusedBrowserPanel
                    && !focusedMarkdownPanel
                    && !focusedSimulatorPanel
                    && !focusedFilePreviewTextEditor
            }
        }

        /// Evaluates command availability against the palette’s captured panel context.
        func isAvailable(commandPaletteContext context: CommandPaletteContextSnapshot) -> Bool {
            if self == .commandPaletteVisible {
                return true
            }
            return isAvailable(
                focusedBrowserPanel: context.bool(CommandPaletteContextKeys.panelIsBrowser),
                focusedMarkdownPanel: context.bool(CommandPaletteContextKeys.panelIsMarkdown),
                focusedSimulatorPanel: context.bool(CommandPaletteContextKeys.panelIsSimulator),
                focusedFilePreviewTextEditor: context.bool(CommandPaletteContextKeys.panelIsFilePreviewTextEditor),
                rightSidebarFocused: false,
                workspaceCanvasLayout: context.bool(CommandPaletteContextKeys.workspaceCanvasLayout)
            )
        }

        /// The settings predicate equivalent to this built-in focus scope.
        var defaultWhenClause: ShortcutWhenClause {
            switch self {
            case .application: return .always
            case .commandPaletteVisible: return .key(ShortcutContextKnownKey.commandPaletteVisible.rawValue)
            case .nonBrowserPanel: return .and(.not(.atom(.browserFocus)), .not(.atom(.sidebarFocus)))
            case .outsideBrowserPanel: return .not(.atom(.browserFocus))
            case .browserPanel: return .atom(.browserFocus)
            case .viewerPanel: return .or(.atom(.browserFocus), .atom(.markdownFocus))
            case .browserOrFilePreviewTextEditor:
                return .or(.atom(.browserFocus), .atom(.filePreviewTextEditorFocus))
            case .filePreviewTextEditor:
                return .atom(.filePreviewTextEditorFocus)
            case .markdownPanel: return .atom(.markdownFocus)
            case .simulatorPanel: return .atom(.simulatorFocus)
            case .rightSidebarFocus: return .atom(.sidebarFocus)
            case .canvasLayout: return .key(ShortcutContextKnownKey.workspaceCanvasLayout.rawValue)
            case .canvasLayoutOutsideFocusedContent:
                return .and(
                    .key(ShortcutContextKnownKey.workspaceCanvasLayout.rawValue),
                    .and(
                        .not(.atom(.browserFocus)),
                        .and(
                            .not(.atom(.markdownFocus)),
                            .and(
                                .not(.atom(.filePreviewTextEditorFocus)),
                                .not(.atom(.simulatorFocus))
                            )
                        )
                    )
                )
            }
        }
    }

    var hasPriorityShortcutRouting: Bool {
        switch self {
        case .switchRightSidebarToFiles, .switchRightSidebarToFind,
             .switchRightSidebarToSessions, .switchRightSidebarToFeed, .switchRightSidebarToDock,
             .switchRightSidebarToMachines,
             .commandPaletteNext, .commandPalettePrevious:
            return true
        default:
            return false
        }
    }

    /// The built-in focus scope used when no configured when clause overrides it.
    var shortcutContext: ShortcutContext {
        switch self {
        case .diffViewerScrollDown, .diffViewerScrollUp,
             .diffViewerScrollHalfPageDown, .diffViewerScrollHalfPageUp,
             .diffViewerScrollDownEmacs, .diffViewerScrollUpEmacs, .diffViewerScrollToBottom,
             .diffViewerScrollToTop:
            return .viewerPanel
        case .diffViewerOpenFileSearch:
            return .browserPanel
        case .commandPaletteNext, .commandPalettePrevious:
            return .commandPaletteVisible
        case .switchRightSidebarToFiles, .switchRightSidebarToFind, .switchRightSidebarToSessions,
             .switchRightSidebarToFeed, .switchRightSidebarToDock, .switchRightSidebarToMachines, .fileExplorerOpenSelection,
             .fileExplorerOpenSelectionFinderAlias:
            return .rightSidebarFocus
        case .renameTab, .renameWorkspace, .sendCtrlFToTerminal, .pasteLastScreenshot, .sizeTerminalToMyWindow, .clearScreenKeepScrollback:
            return .nonBrowserPanel
        case .focusHistoryBack, .focusHistoryForward:
            return .outsideBrowserPanel
        case .browserBack, .browserForward, .browserReload, .browserHardReload,
             .toggleBrowserDeveloperTools, .showBrowserJavaScriptConsole, .toggleBrowserFocusMode,
             .toggleBrowserDesignMode:
            return .browserPanel
        case .browserZoomIn, .browserZoomOut, .browserZoomReset:
            return .browserOrFilePreviewTextEditor
        case .toggleFileEditorWordWrap:
            return .filePreviewTextEditor
        case .markdownZoomIn, .markdownZoomOut, .markdownZoomReset:
            return .markdownPanel
        case .canvasZoomIn, .canvasZoomOut, .canvasZoomReset:
            return .canvasLayoutOutsideFocusedContent
        case .canvasRevealFocusedPane, .canvasOverview,
             .canvasTidy, .canvasAlignLeft, .canvasAlignRight,
             .canvasAlignTop, .canvasAlignBottom, .canvasEqualizeWidths,
             .canvasEqualizeHeights, .canvasDistributeHorizontally, .canvasDistributeVertically:
            return .canvasLayout
        case .saveLayoutTemplate:
            return .application
        default:
            return .application
        }
    }
}
