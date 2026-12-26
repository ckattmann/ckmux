import Foundation
import CmuxFoundation
import CmuxTerminal
import CmuxTerminalCore

enum WorkspaceTerminalFontSizeChange: Equatable {
    case relative(TerminalFontSizeDeltaTransform)
    case resetThen(TerminalFontSizeDeltaTransform)

    static func relative(
        _ orderedRuntimePointDeltas: [Float32]
    ) -> WorkspaceTerminalFontSizeChange {
        guard orderedRuntimePointDeltas.allSatisfy(\.isFinite) else {
            return .relative(TerminalFontSizeDeltaTransform())
        }
        return .relative(
            TerminalFontSizeDeltaTransform(
                orderedRuntimePointDeltas: orderedRuntimePointDeltas
            )
        )
    }

    static func resetThen(
        _ orderedRuntimePointDeltas: [Float32]
    ) -> WorkspaceTerminalFontSizeChange {
        guard orderedRuntimePointDeltas.allSatisfy(\.isFinite) else {
            return .resetThen(TerminalFontSizeDeltaTransform())
        }
        return .resetThen(
            TerminalFontSizeDeltaTransform(
                orderedRuntimePointDeltas: orderedRuntimePointDeltas
            )
        )
    }

    var isNoOp: Bool {
        if case .relative(let transform) = self {
            return transform.isIdentity
        }
        return false
    }

    var nativeActionUpperBoundPerLiveSurface: Int {
        switch self {
        case .relative:
            return 1
        case .resetThen(let transform):
            return transform.isIdentity ? 1 : 2
        }
    }

    mutating func appendReset() {
        self = .resetThen([])
    }

    func resultingInheritanceLineage(
        from sourceLineage: TerminalFontSizeLineage?,
        configuredRuntimePoints: Float32,
        magnificationPercent: Int
    ) -> TerminalFontSizeLineage {
        let policy = TerminalFontSizePolicy()
        let configuredRuntimePoints = policy.clampedRuntimePoints(
            configuredRuntimePoints
        )

        let startingRuntimePoints: Float32
        let transform: TerminalFontSizeDeltaTransform
        switch self {
        case .relative(let relativeTransform):
            startingRuntimePoints = sourceLineage.map {
                CmuxSurfaceConfigTemplate.runtimeFontSize(
                    fromBasePoints: $0.basePoints,
                    percent: magnificationPercent
                )
            } ?? configuredRuntimePoints
            transform = relativeTransform
        case .resetThen(let resetTransform):
            startingRuntimePoints = configuredRuntimePoints
            transform = resetTransform
        }

        let boundedStartingRuntimePoints = policy.clampedRuntimePoints(
            startingRuntimePoints
        )
        let finalRuntimePoints = transform.applying(
            to: boundedStartingRuntimePoints
        )
        let isExplicitOverride: Bool
        switch self {
        case .relative:
            // A bound no-op can claim an existing terminal's size, but a
            // terminal-free workspace has no size to pin until it changes.
            isExplicitOverride = sourceLineage != nil
                || finalRuntimePoints != boundedStartingRuntimePoints
        case .resetThen(let resetTransform):
            isExplicitOverride = !resetTransform.isIdentity
        }
        return TerminalFontSizeLineage(
            basePoints: CmuxSurfaceConfigTemplate.baseFontSize(
                fromRuntimePoints: finalRuntimePoints,
                percent: magnificationPercent
            ),
            isExplicitOverride: isExplicitOverride
        )
    }
}

@MainActor
@discardableResult
func cmuxApplyTerminalFontSizeChange(
    _ change: WorkspaceTerminalFontSizeChange,
    to terminalPanel: TerminalPanel,
    configuredRuntimePoints: Float32,
    magnificationPercent: Int =
        GlobalFontMagnification.storedPercent
) -> TerminalFontSizeMutationOutcome {
    switch change {
    case .relative(let transform):
        return terminalPanel.surface.adjustFontSizeOutcome(
            applying: transform,
            fallbackRuntimePoints: configuredRuntimePoints,
            magnificationPercent: magnificationPercent
        )
    case .resetThen(let transform):
        let resetOutcome = terminalPanel.surface.resetFontSizeOutcome(
            toConfiguredRuntimePoints: configuredRuntimePoints,
            magnificationPercent: magnificationPercent
        )
        guard resetOutcome.didSucceed else { return .failed }
        guard !transform.isIdentity else { return resetOutcome }
        let adjustmentOutcome =
            terminalPanel.surface.adjustFontSizeOutcome(
                applying: transform,
                fallbackRuntimePoints: configuredRuntimePoints,
                magnificationPercent: magnificationPercent
            )
        guard adjustmentOutcome.didSucceed else { return .failed }
        return resetOutcome.didChange || adjustmentOutcome.didChange
            ? .applied
            : .alreadySatisfied
    }
}

extension Workspace {
    func beginTerminalFontSizeChangeInheritance(
        token: UUID,
        change: WorkspaceTerminalFontSizeChange,
        configuredRuntimePoints: Float32,
        magnificationPercent: Int =
            GlobalFontMagnification.storedPercent,
        fallbackLineage: TerminalFontSizeLineage? = nil,
        fallbackLineageAlreadyIncludesChange: Bool = false
    ) -> TerminalFontSizeChangeInheritanceContext {
        let preferredSourcePanel =
            lastRememberedTerminalPanelForConfigInheritance()
        let context = TerminalFontSizeChangeInheritanceContext(
            token: token,
            change: change,
            configuredRuntimePoints: configuredRuntimePoints,
            magnificationPercent: magnificationPercent,
            preferredSourcePanel: preferredSourcePanel,
            fallbackLineage:
                fallbackLineage
                ?? lastRememberedTerminalFontSizeLineageForConfigInheritance(),
            fallbackLineageAlreadyIncludesChange:
                fallbackLineageAlreadyIncludesChange
        )
        activeTerminalFontSizeChangeInheritanceContext = context
        rememberTerminalFontSizeLineageForConfigInheritance(
            context.fallbackLineage
        )
        _dockSplit?.beginTerminalFontSizeChangeInheritance(
            token: token,
            change: change,
            configuredRuntimePoints: configuredRuntimePoints,
            magnificationPercent: magnificationPercent,
            fallbackLineage: context.fallbackLineage,
            fallbackLineageAlreadyIncludesChange: true
        )
        return context
    }

    func endTerminalFontSizeChangeInheritance(token: UUID) {
        guard activeTerminalFontSizeChangeInheritanceContext?.token == token else {
            return
        }
        activeTerminalFontSizeChangeInheritanceContext = nil
        _dockSplit?.endTerminalFontSizeChangeInheritance(token: token)
    }

    func completeTerminalFontSizeChange(
        _ change: WorkspaceTerminalFontSizeChange,
        participatingLineage: TerminalFontSizeLineage?,
        configuredRuntimePoints: Float32,
        magnificationPercent: Int =
            GlobalFontMagnification.storedPercent
    ) {
        refreshTerminalFontSizeInheritanceSource(
            participatingLineage: participatingLineage,
            magnificationPercent: magnificationPercent
        )
        if case .resetThen(let transform) = change {
            let resetLineage = configuredTerminalFontSizeLineage(
                configuredRuntimePoints: configuredRuntimePoints,
                magnificationPercent: magnificationPercent,
                applying: transform
            )
            if resetLineage.isExplicitOverride {
                rememberTerminalFontSizeLineageForConfigInheritance(
                    resetLineage
                )
            } else if lastRememberedTerminalPanelForConfigInheritance() == nil {
                clearTerminalFontSizeLineageForConfigInheritance()
            }
        } else if lastRememberedTerminalPanelForConfigInheritance() == nil,
                  lastRememberedTerminalFontSizeLineageForConfigInheritance()?
                    .isExplicitOverride == false {
            clearTerminalFontSizeLineageForConfigInheritance()
        }
        _dockSplit?.rememberTerminalFontSizeLineageForNewTerminals(
            fallback:
                lastRememberedTerminalFontSizeLineageForConfigInheritance(),
            magnificationPercent: magnificationPercent
        )
    }

    private func configuredTerminalFontSizeLineage(
        configuredRuntimePoints: Float32,
        magnificationPercent: Int,
        applying transform: TerminalFontSizeDeltaTransform =
            TerminalFontSizeDeltaTransform()
    ) -> TerminalFontSizeLineage {
        let policy = TerminalFontSizePolicy()
        let configuredRuntimePoints = policy.clampedRuntimePoints(
            configuredRuntimePoints
        )
        let finalRuntimePoints = transform.applying(
            to: configuredRuntimePoints
        )
        return TerminalFontSizeLineage(
            basePoints: CmuxSurfaceConfigTemplate.baseFontSize(
                fromRuntimePoints: finalRuntimePoints,
                percent: magnificationPercent
            ),
            isExplicitOverride: finalRuntimePoints != configuredRuntimePoints
        )
    }

    private func refreshTerminalFontSizeInheritanceSource(
        participatingLineage: TerminalFontSizeLineage?,
        magnificationPercent: Int
    ) {
        if let mainTerminalPanel =
            lastRememberedTerminalPanelForConfigInheritance()
                ?? terminalPanelForConfigInheritance() {
            rememberTerminalConfigInheritanceSource(
                mainTerminalPanel,
                magnificationPercent: magnificationPercent
            )
            return
        }
        if let participatingLineage {
            rememberTerminalFontSizeLineageForConfigInheritance(
                participatingLineage
            )
        }
    }
}
