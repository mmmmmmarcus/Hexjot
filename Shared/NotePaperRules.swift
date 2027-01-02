import CoreGraphics
import Foundation
import SwiftUI

extension LinedPaperColor {
    // The thumbnail always shows the light paper, even in dark mode.
    var lightRule: Color {
        switch self {
        case .white: Color(.sRGB, red: 187/255, green: 221/255, blue: 248/255)
        case .yellow: Color(red: 0.52, green: 0.35, blue: 0.02).opacity(0.24)
        case .green: Color(red: 0.08, green: 0.36, blue: 0.17).opacity(0.23)
        }
    }

    var darkRule: Color {
        switch self {
        case .white: Color(white: 67/255)
        case .yellow: Color(red: 1, green: 0.84, blue: 0.42).opacity(0.16)
        case .green: Color(red: 0.57, green: 0.94, blue: 0.68).opacity(0.16)
        }
    }
}


/// Lined Paper geometry in the text view's flipped coordinates; pure for `Tools/note-test.swift`.
enum NotePaperRules {
    /// Place the margin in the existing gutter, without changing the text inset.
    static let marginGap: CGFloat = 10

    static func marginX(textInset: CGFloat, scale: CGFloat) -> CGFloat {
        snapped(max(strokeWidth(scale: scale) / 2, textInset - marginGap), scale: scale)
    }

    /// Rules and the margin are two device pixels wide: one point on Retina, crisp on any display.
    static func strokeWidth(scale: CGFloat) -> CGFloat {
        2 / max(scale, 1)
    }

    /// A two-pixel stroke centred on a pixel boundary covers two whole pixels instead of smearing.
    static func snapped(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        let scale = max(scale, 1)
        return (value * scale).rounded(.down) / scale
    }

    /// Indices n ≥ 0 of rows `firstRuleY + n * rowHeight` inside `minY...maxY` (the dirty rect only).
    static func rowRange(
        firstRuleY: CGFloat, rowHeight: CGFloat, minY: CGFloat, maxY: CGFloat
    ) -> ClosedRange<Int>? {
        guard rowHeight > 0, minY.isFinite, maxY.isFinite, firstRuleY.isFinite, maxY >= minY
        else { return nil }
        let first = max(0, Int(((minY - firstRuleY) / rowHeight).rounded(.up)))
        let lastValue = ((maxY - firstRuleY) / rowHeight).rounded(.down)
        guard lastValue >= CGFloat(first) else { return nil }
        return first...Int(lastValue)
    }

    /// The continuation rules below the text, starting at `firstRuleY`, that fall in `minY...maxY`.
    static func continuationRules(
        firstRuleY: CGFloat, rowHeight: CGFloat, minY: CGFloat, maxY: CGFloat
    ) -> [CGFloat] {
        guard let rows = rowRange(
            firstRuleY: firstRuleY, rowHeight: rowHeight, minY: minY, maxY: maxY)
        else { return [] }
        return rows.map { firstRuleY + CGFloat($0) * rowHeight }
    }
}
