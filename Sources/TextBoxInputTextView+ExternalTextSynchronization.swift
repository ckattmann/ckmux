import AppKit

extension TextBoxInputTextView {
    /// Projects binding-visible content while restoring private pending-paste selections.
    @MainActor
    func bindingContentForPreservation() -> (
        text: String,
        attachments: [TextBoxAttachment]
    ) {
        guard pendingPasteReservations.values.contains(
            where: { $0.usesMarker }
        ) else {
            return (plainText(), inlineAttachments())
        }
        let projectedParts = TextBoxSubmissionFormatter.parts(
            from: attributedContentForPreservation()
        )
        var projectedText = ""
        var projectedAttachments: [TextBoxAttachment] = []
        for part in projectedParts {
            switch part {
            case .text(let text):
                projectedText += text
            case .attachment(let attachment):
                projectedAttachments.append(attachment)
            }
        }
        return (projectedText, projectedAttachments)
    }
}
