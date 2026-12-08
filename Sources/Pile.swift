import SpriteKit

/// A height-map of settled snow along a horizontal edge (window top, Dock, ground).
final class Pile {
    static let binW: CGFloat = 3
    private(set) var width: CGFloat
    private(set) var h: [CGFloat]
    var covered: [Bool]
    /// Max visible height per bin: a window in front whose bottom edge sits inside the pile cuts it off.
    var limit: [CGFloat]
    let maxH: CGFloat
    let spillsAtEdges: Bool
    let node = SKNode()
    private let fill = SKShapeNode()
    private let shade = SKShapeNode()
    var dirty = true
    private var active = true
    var spillL: CGFloat = 0
    var spillR: CGFloat = 0

    init(width: CGFloat, maxH: CGFloat, spills: Bool) {
        self.width = max(width, Pile.binW)
        self.maxH = maxH
        self.spillsAtEdges = spills
        let n = max(2, Int(ceil(self.width / Pile.binW)))
        h = Array(repeating: 0, count: n)
        covered = Array(repeating: false, count: n)
        limit = Array(repeating: .infinity, count: n)
        fill.fillColor = NSColor(white: 1, alpha: 0.97)
        fill.strokeColor = NSColor(calibratedRed: 0.86, green: 0.91, blue: 0.98, alpha: 0.9)
        fill.lineWidth = 0.8
        fill.isAntialiased = true
        shade.fillColor = NSColor(calibratedRed: 0.55, green: 0.64, blue: 0.80, alpha: 0.45)
        shade.strokeColor = .clear
        shade.position = CGPoint(x: 0.6, y: -1.6)
        node.addChild(shade)
        node.addChild(fill)
    }

    var count: Int { h.count }

    @inline(__always) func index(_ x: CGFloat) -> Int {
        min(max(Int(x / Pile.binW), 0), h.count - 1)
    }

    func height(at x: CGFloat) -> CGFloat {
        guard x >= 0, x < width else { return 0 }
        let i = index(x)
        return covered[i] ? 0 : min(h[i], limit[i])
    }

    func isCovered(at x: CGFloat) -> Bool {
        guard x >= 0, x < width else { return true }
        return covered[index(x)]
    }

    func add(at x: CGFloat, area: CGFloat) {
        guard x >= 0, x < width else { return }
        let i = index(x)
        let dh = area / Pile.binW
        h[i] += dh * 0.5
        h[i > 0 ? i - 1 : i] += dh * 0.25
        h[i < h.count - 1 ? i + 1 : i] += dh * 0.25
        active = true
        dirty = true
    }

    /// Scoop snow around x; returns area removed.
    func take(around x: CGFloat, radius: CGFloat) -> CGFloat {
        let a = index(x - radius), b = index(x + radius)
        var area: CGFloat = 0
        for i in a...b where !covered[i] {
            let d = abs((CGFloat(i) + 0.5) * Pile.binW - x) / radius
            let f = max(0, 1 - d * d)
            let r = h[i] * f
            h[i] -= r
            area += r * Pile.binW
        }
        active = true
        dirty = true
        return area
    }

    /// Clear bins in [x0, x1); returns area removed.
    func clear(from x0: CGFloat, to x1: CGFloat, keep: CGFloat = 0) -> CGFloat {
        guard x1 > 0, x0 < width else { return 0 }
        var area: CGFloat = 0
        for i in index(x0)...index(x1) {
            let r = h[i] * (1 - keep)
            h[i] -= r
            area += r * Pile.binW
        }
        active = true
        dirty = true
        return area
    }

    /// Remove a fraction of visible snow, grouped into chunks (local x, local y, area).
    func removeFraction(_ f: CGFloat, group: Int = 6) -> [(x: CGFloat, y: CGFloat, area: CGFloat)] {
        var out: [(x: CGFloat, y: CGFloat, area: CGFloat)] = []
        var i = 0
        while i < h.count {
            let end = min(i + group, h.count)
            var a: CGFloat = 0, top: CGFloat = 0
            for j in i..<end where !covered[j] {
                let r = h[j] * f
                top = max(top, h[j])
                h[j] -= r
                a += r * Pile.binW
            }
            if a > 0.4 { out.append((CGFloat(i + end) / 2 * Pile.binW, top * 0.5, a)) }
            i = end
        }
        active = true
        dirty = true
        return out
    }

    func resize(to w: CGFloat) {
        let nw = max(w, Pile.binW)
        guard abs(nw - width) > 0.5 else { return }
        let n = max(2, Int(ceil(nw / Pile.binW)))
        let old = h
        var nh = Array(repeating: CGFloat(0), count: n)
        for i in 0..<n {
            let src = CGFloat(i) / CGFloat(n - 1) * CGFloat(old.count - 1)
            let a = Int(src), b = min(a + 1, old.count - 1), t = src - CGFloat(a)
            nh[i] = old[a] * (1 - t) + old[b] * t
        }
        width = nw
        h = nh
        covered = Array(repeating: false, count: n)
        limit = Array(repeating: .infinity, count: n)
        active = true
        dirty = true
    }

    var meanHeight: CGFloat {
        var s: CGFloat = 0, c: CGFloat = 0
        for i in 0..<h.count where !covered[i] { s += h[i]; c += 1 }
        return c > 0 ? s / c : 0
    }

    var isEmpty: Bool { !h.contains { $0 > 0.3 } }

    /// Let snow slump to its angle of repose; spill over the ends.
    func relax() {
        guard active else { return }
        let n = h.count
        let s: CGFloat = 1.3
        var moved: CGFloat = 0
        for i in 0..<(n - 1) {
            let d = h[i] - h[i + 1]
            if d > s {
                let m = (d - s) * 0.5; h[i] -= m; h[i + 1] += m; moved += m
            } else if d < -s {
                let m = (-d - s) * 0.5; h[i] += m; h[i + 1] -= m; moved += m
            }
        }
        if spillsAtEdges {
            let es: CGFloat = 2.2
            if h[0] > es { spillL += (h[0] - es) * Pile.binW; h[0] = es; moved += 0.1 }
            if h[n - 1] > es { spillR += (h[n - 1] - es) * Pile.binW; h[n - 1] = es; moved += 0.1 }
        }
        for i in 0..<n where h[i] > maxH { h[i] = maxH }
        dirty = true
        if moved < 0.02 { active = false }
    }

    func rebuild() {
        guard dirty else { return }
        dirty = false
        // Only outline stretches of snow that are actually visible, so nothing
        // (not even the edge stroke) is drawn where a window in front hides the pile.
        let path = CGMutablePath()
        var any = false
        let n = h.count
        func vis(_ i: Int) -> CGFloat { covered[i] ? 0 : max(0, min(h[i], limit[i])) }
        var i = 0
        while i < n {
            guard vis(i) > 0.35 else { i += 1; continue }
            var j = i
            while j + 1 < n && vis(j + 1) > 0.35 { j += 1 }
            any = true
            let x0 = CGFloat(i) * Pile.binW, x1 = CGFloat(j + 1) * Pile.binW
            path.move(to: CGPoint(x: x0, y: 0))
            var prev = CGPoint(x: x0, y: 0)
            for k in i...j {
                let p = CGPoint(x: (CGFloat(k) + 0.5) * Pile.binW, y: vis(k))
                path.addQuadCurve(to: CGPoint(x: (prev.x + p.x) / 2, y: (prev.y + p.y) / 2), control: prev)
                prev = p
            }
            path.addQuadCurve(to: CGPoint(x: x1, y: 0), control: prev)
            path.closeSubpath()
            i = j + 1
        }
        fill.path = any ? path : nil
        shade.path = fill.path
    }
}
