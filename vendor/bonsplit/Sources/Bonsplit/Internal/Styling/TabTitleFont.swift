import AppKit
import SwiftUI

/// System font that falls back to an installed Nerd Font for prompt icons in titles.
@MainActor
enum TabTitleFont {
    private static var cache: [CGFloat: Font] = [:]

    private static let nerdFontFamily: String? = {
        let families = NSFontManager.shared.availableFontFamilies.filter { $0.contains("Nerd Font") }
        return families.first { $0.hasPrefix("Symbols Nerd Font") } ?? families.first
    }()

    static func font(sizePt: CGFloat) -> Font {
        if let cached = cache[sizePt] { return cached }
        let base = NSFont.systemFont(ofSize: sizePt)
        var font = Font.system(size: sizePt)
        if let nerdFontFamily {
            let descriptor = base.fontDescriptor.addingAttributes([
                .cascadeList: [NSFontDescriptor(fontAttributes: [.family: nerdFontFamily])]
            ])
            if let cascaded = NSFont(descriptor: descriptor, size: sizePt) {
                font = Font(cascaded)
            }
        }
        cache[sizePt] = font
        return font
    }
}
