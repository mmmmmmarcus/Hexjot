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
