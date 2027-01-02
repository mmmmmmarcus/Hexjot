import Foundation

/// An interactive drag exposes at most the current page and one neighbour.
/// Settings occupies index -1. Never wrap camera access across either edge.
enum GlassVisibility {
    static func needsPreview(current: Int, pull: CGFloat, count: Int, isGlass: (Int) -> Bool) -> Bool {
        func visible(_ index: Int) -> Bool {
            index >= 0 && index < count && isGlass(index)
        }
        if visible(current) { return true }
        guard pull != 0 else { return false }
        return visible(current + (pull < 0 ? 1 : -1))
    }
}

/// Rank rear camera formats by usable frame rate, then by processing cost.
struct CameraPreviewMode {
    let pixels: Int
    let minimumFPS: Double
    let maximumFPS: Double

    static func best(in modes: [Self], displayFPS: Int) -> (index: Int, fps: Double)? {
        let ceiling = Double(min(120, displayFPS))
        var best: (index: Int, fps: Double)?
        for (index, mode) in modes.enumerated() {
            let fps = min(mode.maximumFPS, ceiling)
            guard fps > 0, fps >= mode.minimumFPS else { continue }
            if let best {
                if fps < best.fps { continue }
                if fps == best.fps && mode.pixels >= modes[best.index].pixels { continue }
            }
            best = (index, fps)
        }
        return best
    }
}
