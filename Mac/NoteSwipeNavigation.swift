import Foundation

/// Settings is a page in the Mac window, never a note in the synced collection.
enum NotePageID: Hashable {
    case settings
    case note(UUID)

    func neighbor(_ direction: NoteNavigationDirection, in pages: [Self]) -> Self? {
        guard let index = pages.firstIndex(of: self) else { return nil }
        let target = index + (direction == .next ? 1 : -1)
        return pages.indices.contains(target) ? pages[target] : nil
    }
}

/// The part of a scroll event's phase the swipe decision reads, free of AppKit.
enum NoteSwipePhase: Equatable, Sendable {
    case began
    case changed
    case ended
    case cancelled
    /// Inertia the system keeps sending after the fingers lift.
    case momentum
    /// No gesture is underway, such as fingers resting on the surface before any travel.
    case idle
}

/// Turns one sideways scroll gesture over the editor into at most one Note change.
struct NoteSwipeTracker: Equatable, Sendable {
    /// Minimum travel for a deliberate flick. Slower drags commit at 20% of the window, capped at 112 pt.
    static let fireDistance = 32.0
    /// Wait for enough movement to distinguish a swipe from initial finger jitter.
    static let axisLockDistance = 8.0
    /// How many times the sideways travel must outweigh the vertical for a gesture to lock horizontal.
    static let horizontalDominance = 1.35

    struct Outcome: Equatable, Sendable {
        /// True when the scroll view must not see the event as an ordinary scroll.
        let consumesEvent: Bool
        let navigation: NoteNavigationDirection?

        static let forwarded = Outcome(consumesEvent: false, navigation: nil)
    }

    private enum Axis: Equatable, Sendable {
        case undecided
        case vertical
        case horizontal
    }

    /// False until a gesture begins here, so one that started over another view is never adopted.
    private var isTracking = false
    private var axis = Axis.undecided
    /// The finger's travel since the gesture began; positive is rightwards.
    private var fingerTravelX = 0.0
    private var travelY = 0.0
    private struct Sample: Equatable, Sendable {
        let time: TimeInterval
        let position: Double
    }
    private var samples: [Sample] = []
    private var peakTravel = 0.0
    var horizontalTravel: Double? { axis == .horizontal ? fingerTravelX : nil }
    private var swallowsMomentum = false

    /// Takes the event's scrolling deltas in points and its natural-scrolling flag.
    mutating func handle(
        phase: NoteSwipePhase, deltaX: Double, deltaY: Double, isDirectionInverted: Bool,
        time: TimeInterval, width: Double
    ) -> Outcome {
        switch phase {
        case .idle:
            return .forwarded
        case .momentum:
            return Outcome(consumesEvent: swallowsMomentum, navigation: nil)
        case .began:
            self = NoteSwipeTracker()
            isTracking = true
            _ = advance(deltaX: deltaX, deltaY: deltaY, isDirectionInverted: isDirectionInverted, time: time)
            // The scroll view sees every gesture open and close, so its own bookkeeping stays paired.
            return .forwarded
        case .changed:
            guard isTracking else { return .forwarded }
            return advance(deltaX: deltaX, deltaY: deltaY, isDirectionInverted: isDirectionInverted, time: time)
        case .ended, .cancelled:
            if isTracking, phase == .ended, deltaX != 0 {
                _ = advance(deltaX: deltaX, deltaY: deltaY, isDirectionInverted: isDirectionInverted, time: time)
            }
            let wasHorizontal = axis == .horizontal
            let direction = wasHorizontal && phase == .ended ? release(time: time, width: width) : nil
            self = NoteSwipeTracker()
            swallowsMomentum = wasHorizontal
            return Outcome(consumesEvent: false, navigation: direction)
        }
    }

    private mutating func advance(deltaX: Double, deltaY: Double, isDirectionInverted: Bool, time: TimeInterval) -> Outcome {
        // Deltas say where the content moves; natural scrolling moves it with the finger, classic against it.
        guard axis != .vertical else { return .forwarded }
        let dx = isDirectionInverted ? deltaX : -deltaX
        fingerTravelX += dx
        travelY += deltaY
        if fingerTravelX * peakTravel < 0 || abs(fingerTravelX) > abs(peakTravel) {
            peakTravel = fingerTravelX
        }
        // A stationary sample or a small final delta must not erase a flick.
        samples.removeAll { time - $0.time > 0.10 }
        if dx != 0 || samples.isEmpty {
            samples.append(Sample(time: time, position: fingerTravelX))
        }
        if axis == .undecided {
            let x = abs(fingerTravelX), y = abs(travelY)
            if x >= Self.axisLockDistance && x >= y * Self.horizontalDominance {
                axis = .horizontal
            } else if y >= Self.axisLockDistance && (y >= x || y >= 16) {
                axis = .vertical
            }
        }
        guard axis == .horizontal else { return .forwarded }
        return Outcome(consumesEvent: true, navigation: nil)
    }

    private func release(time: TimeInterval, width: Double) -> NoteNavigationDirection? {
        let distance = abs(fingerTravelX)
        let threshold = min(width * 0.20, 112)
        // Ignore small release jitter, but respect a deliberate pull back.
        guard abs(peakTravel) - distance < 20 else { return nil }
        if distance < threshold {
            guard distance >= Self.fireDistance,
                  let first = samples.first(where: { time - $0.time <= 0.10 }),
                  let last = samples.last, time - last.time < 0.08 else { return nil }
            let elapsed = max(1.0 / 120, last.time - first.time)
            let speed = (fingerTravelX - first.position) / elapsed
            guard speed * (fingerTravelX < 0 ? -1 : 1) >= 350 else { return nil }
        }
        return fingerTravelX < 0 ? .next : .previous
    }
}

enum HistoryScrub {
    static let spacing: CGFloat = 14

    static func position(start: CGFloat, translation: CGFloat, count: Int) -> CGFloat {
        max(0, min(CGFloat(count - 1), start + translation / spacing))
    }

    static func index(start: Int, translation: CGFloat, count: Int) -> Int {
        Int(position(start: CGFloat(start), translation: translation, count: count).rounded())
    }
}
