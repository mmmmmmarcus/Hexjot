import Foundation

/// Which side a newly opened Note slides in from. Foundation-only and pure so `Tools/note-ios-test.swift` pins it.
enum NoteSwitchMotion {
    /// Match the Mac's resistance past the last note, capped at 12% of a page.
    static func endStretch(distance: CGFloat, width: CGFloat) -> CGFloat {
        guard distance > 0, width > 0 else { return 0 }
        return 0.12 * width * distance / (0.35 * width + distance)
    }

    /// Keep the end markers selected when the finger travels beyond the strip.
    static func markerIndex(x: CGFloat, width: CGFloat, count: Int, rightToLeft: Bool) -> Int? {
        guard width > 0, count > 0 else { return nil }
        let fraction = min(1, max(0, x / width))
        let slot = min(count - 1, Int(fraction * CGFloat(count)))
        return rightToLeft ? count - 1 - slot : slot
    }

    static func emphasis(index: Int, position: CGFloat) -> CGFloat {
        max(0, 1 - abs(CGFloat(index) - max(0, position)))
    }

    /// 1 slides in from the right, -1 from the left. A page turn wins over positions, since next wraps from the last Note to the first.
    static func direction(
        from old: UUID, to new: UUID, oldOrder: [UUID], newOrder: [UUID],
        navigation: NoteNavigationDirection?
    ) -> Int {
        if let navigation { return navigation == .next ? 1 : -1 }
        // A sync can replace a default page with a note from another device.
        guard let target = newOrder.firstIndex(of: new),
            let source = newOrder.firstIndex(of: old) ?? oldOrder.firstIndex(of: old)
        else { return 1 }
        return target >= source ? 1 : -1
    }
}

/// The extra page sits before note one. A short flick can leave it, never enter it.
enum SettingsPull {
    static func progress(distance: CGFloat, width: CGFloat, exiting: Bool) -> CGFloat {
        let x = min(1, max(0, distance / max(1, width)))
        return exiting ? x : x * (0.65 + 0.35 * x)
    }

    static func commits(distance: CGFloat, predicted: CGFloat, width: CGFloat, exiting: Bool) -> Bool {
        let threshold = exiting ? min(112, width * 0.2) : min(280, width * 0.44)
        let minimum = exiting ? 24 : min(160, width * 0.28)
        return distance >= minimum && predicted >= distance * 0.6 &&
            distance + min(max(0, predicted - distance), threshold * 0.25) >= threshold
    }
}
