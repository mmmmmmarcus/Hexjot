import SwiftUI
enum Theme {
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 10
        static let xl: CGFloat = 12
        static let xxl: CGFloat = 20
    }
    enum Radius {
        static let window: CGFloat = 20
        static let card: CGFloat = 10
        static let noteCheckbox: CGFloat = 4
    }
    enum Size {
        static let noteWindowWidth: CGFloat = 440
        static let noteWindowHeight: CGFloat = 360
        static let noteWindowMinimumWidth: CGFloat = 360
        static let noteWindowMinimumHeight: CGFloat = 180
        static let noteToolbarHeight: CGFloat = 48
        static let noteToolbarButton: CGFloat = 28
        static let noteEmojiFont: CGFloat = 14.4
        // Keep a generous hit target even though the emoji itself is small.
        static let noteEmojiMarker: CGFloat = 32
        static let noteDot: CGFloat = 5
        static let noteDotSelected: CGFloat = 8
        static let noteToolbarTitleInset = Spacing.xl + noteToolbarButton
    }
    enum Colors {
        static let textHalo = adaptive(dark: .black.opacity(0.9), light: .white.opacity(0.95))
        static let separator = adaptive(dark: .white.opacity(0.10), light: .black.opacity(0.12))
        static let controlSurface = adaptive(dark: .white.opacity(0.10), light: .black.opacity(0.08))
        static let border = adaptive(dark: .white.opacity(0.20), light: .black.opacity(0.18))
        static let textSecondary = adaptive(dark: .white.opacity(0.60), light: .black.opacity(0.62))
        static let textTertiary = adaptive(dark: .white.opacity(0.40), light: .black.opacity(0.42))
        static let noteCaret = adaptive(dark: .white.opacity(0.75), light: .black.opacity(0.75))
        static let noteSelection = adaptive(dark: .white.opacity(0.24), light: .black.opacity(0.18))
        static func noteTintAccent(_ tint: NoteTint) -> Color {
            if tint == .black { return .white }
            return adaptive(dark: darkNoteTint(tint), light: lightNoteTint(tint))
        }

        /// Mix only the color. Coverage stays constant even with No Color selected.
        static func noteTintWash(_ tint: NoteTint?, strength: Double, paper: Bool) -> Color {
            let neutral = paper ? notePaperBackground : Color(nsColor: .windowBackgroundColor)
            let color = tint.map(noteTintAccent) ?? neutral
            return neutral.mix(with: color, by: strength).opacity(0.36)
        }

        // Lined Paper's untinted page, rules and margin: Clackety Clack's paper stops, opaque in both appearances.
        static let notePaperBackground = adaptive(
            dark: Color(.sRGB, red: 41 / 255, green: 41 / 255, blue: 41 / 255),
            light: Color(.sRGB, red: 1, green: 1, blue: 1))
        static let notePaperRule = adaptive(
            dark: Color(.sRGB, red: 67 / 255, green: 67 / 255, blue: 67 / 255),
            light: Color(.sRGB, red: 187 / 255, green: 221 / 255, blue: 248 / 255))
        static let notePaperMargin = adaptive(
            dark: Color(.sRGB, red: 92 / 255, green: 69 / 255, blue: 76 / 255),
            light: Color(.sRGB, red: 239 / 255, green: 165 / 255, blue: 171 / 255))
        private static func darkNoteTint(_ tint: NoteTint) -> Color {
            switch tint {
            case .red: Color(red: 1.00, green: 0.42, blue: 0.42)
            case .orange: Color(red: 1.00, green: 0.62, blue: 0.31)
            case .yellow: Color(red: 1.00, green: 0.83, blue: 0.35)
            case .green: Color(red: 0.45, green: 0.83, blue: 0.47)
            case .mint: Color(red: 0.36, green: 0.85, blue: 0.78)
            case .blue: Color(red: 0.40, green: 0.68, blue: 1.00)
            case .purple: Color(red: 0.70, green: 0.55, blue: 1.00)
            case .pink: Color(red: 1.00, green: 0.51, blue: 0.72)
            case .frosted: .white
            case .graphite: Color(red: 0.62, green: 0.65, blue: 0.70)
            case .custom(let r, let g, let b):
                Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
            }
        }

        private static func lightNoteTint(_ tint: NoteTint) -> Color {
            switch tint {
            case .red: Color(red: 0.85, green: 0.22, blue: 0.24)
            case .orange: Color(red: 0.85, green: 0.45, blue: 0.09)
            case .yellow: Color(red: 0.76, green: 0.58, blue: 0.05)
            case .green: Color(red: 0.20, green: 0.60, blue: 0.27)
            case .mint: Color(red: 0.10, green: 0.60, blue: 0.55)
            case .blue: Color(red: 0.11, green: 0.44, blue: 0.85)
            case .purple: Color(red: 0.47, green: 0.31, blue: 0.85)
            case .pink: Color(red: 0.83, green: 0.26, blue: 0.50)
            case .frosted: .white
            case .graphite: Color(red: 0.36, green: 0.39, blue: 0.44)
            case .custom(let r, let g, let b):
                Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
            }
        }

        static let brand = Color(red: 0.525, green: 0.231, blue: 1.0)

        private static func adaptive(dark: Color, light: Color) -> Color {
            Color(nsColor: NSColor(name: nil) { NSColor($0.isDark ? dark : light) })
        }
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
