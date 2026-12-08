import AppKit

/// Procedurally painted winter wallpapers, rendered at each screen's native resolution.
enum Wallpapers {
    static let all: [(id: String, name: String)] = [
        ("moonlit-pines", "Moonlit Pines"),
        ("aurora-ridge", "Aurora Ridge"),
        ("cabin-dusk", "Cabin at Dusk"),
        ("blue-hour-village", "Blue Hour Village"),
        ("misty-forest", "Misty Forest"),
    ]

    static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Drift/Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func apply(_ id: String) {
        let ws = NSWorkspace.shared
        let d = UserDefaults.standard
        for screen in NSScreen.screens {
            let key = "originalWallpaper.\(screen.localizedName)"
            if d.string(forKey: key) == nil, let cur = ws.desktopImageURL(for: screen),
               !cur.path.contains("/Drift/Wallpapers/") {
                d.set(cur.absoluteString, forKey: key)
            }
            let px = CGSize(width: screen.frame.width * screen.backingScaleFactor,
                            height: screen.frame.height * screen.backingScaleFactor)
            guard let url = render(id, pixels: px) else { continue }
            try? ws.setDesktopImageURL(url, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ])
        }
    }

    static func restore() {
        let d = UserDefaults.standard
        for screen in NSScreen.screens {
            let key = "originalWallpaper.\(screen.localizedName)"
            if let s = d.string(forKey: key), let url = URL(string: s) {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
                d.removeObject(forKey: key)
            }
        }
    }

    static func render(_ id: String, pixels: CGSize) -> URL? {
        let W = Int(pixels.width), H = Int(pixels.height)
        let url = folder.appendingPathComponent("\(id)-\(W)x\(H).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let p = Painter(ctx: ctx, W: CGFloat(W), H: CGFloat(H), seed: id.unicodeScalars.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1.value) })
        switch id {
        case "aurora-ridge": p.auroraRidge()
        case "cabin-dusk": p.cabinDusk()
        case "blue-hour-village": p.village()
        case "misty-forest": p.mistyForest()
        default: p.moonlitPines()
        }
        guard let img = ctx.makeImage(),
              let data = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { return nil }
        try? data.write(to: url)
        return url
    }
}

func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: a)
}

struct Rand {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func d() -> CGFloat {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return CGFloat(s % 1_000_000) / 1_000_000
    }
    mutating func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * d() }
}

final class Painter {
    let ctx: CGContext
    let W: CGFloat, H: CGFloat, k: CGFloat
    var rng: Rand

    init(ctx: CGContext, W: CGFloat, H: CGFloat, seed: UInt64) {
        self.ctx = ctx; self.W = W; self.H = H
        k = H / 1600
        rng = Rand(seed)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
    }

    // MARK: primitives

    func sky(_ stops: [(CGFloat, UInt32)], y0: CGFloat = 0, y1: CGFloat? = nil) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { hex($0.1) } as CFArray,
                           locations: stops.map { $0.0 })!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1 ?? H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func band(y0: CGFloat, y1: CGFloat, color: UInt32, a0: CGFloat, a1: CGFloat) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: min(y0, y1), width: W, height: abs(y1 - y0)))
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [hex(color, a0), hex(color, a1)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [])
        ctx.restoreGState()
    }

    func glow(_ c: CGPoint, _ r: CGFloat, _ color: UInt32, _ a: CGFloat) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [hex(color, a), hex(color, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    }

    func stars(_ n: Int, minY: CGFloat, maxA: CGFloat = 0.9) {
        for _ in 0..<n {
            let x = rng.r(0, W), y = rng.r(minY, H)
            let s = rng.r(0.6, 2.2) * k
            let a = rng.r(0.2, maxA)
            ctx.setFillColor(hex(0xffffff, a))
            ctx.fillEllipse(in: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2))
            if rng.d() < 0.04 { glow(CGPoint(x: x, y: y), 10 * k, 0xdfe8ff, 0.4) }
        }
    }

    func moon(_ c: CGPoint, _ r: CGFloat) {
        glow(c, r * 7, 0xcfd9ff, 0.22)
        glow(c, r * 2.2, 0xf4f1e2, 0.35)
        ctx.setFillColor(hex(0xfbf6e6))
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        for _ in 0..<7 {
            let a = rng.r(0, .pi * 2), d = rng.r(0, r * 0.65), cr = rng.r(r * 0.06, r * 0.18)
            ctx.setFillColor(hex(0xe2dccb, 0.6))
            ctx.fillEllipse(in: CGRect(x: c.x + cos(a) * d - cr, y: c.y + sin(a) * d - cr, width: cr * 2, height: cr * 2))
        }
    }

    func ridge(base: CGFloat, amp: CGFloat, rough: CGFloat = 0.52) -> [CGPoint] {
        let n = 256
        var ys = [CGFloat](repeating: base, count: n + 1)
        ys[0] = base + rng.r(-amp, amp) * 0.5
        ys[n] = base + rng.r(-amp, amp) * 0.5
        var step = n, a = amp
        while step > 1 {
            let half = step / 2
            var i = half
            while i < n { ys[i] = (ys[i - half] + ys[i + half]) / 2 + rng.r(-a, a); i += step }
            a *= rough
            step = half
        }
        return (0...n).map { CGPoint(x: W * CGFloat($0) / CGFloat(n), y: ys[$0]) }
    }

    func hills(base: CGFloat, amp: CGFloat, freq: CGFloat) -> [CGPoint] {
        let ph1 = rng.r(0, 6), ph2 = rng.r(0, 6)
        return stride(from: CGFloat(0), through: W, by: W / 200).map { x in
            let u = x / W
            return CGPoint(x: x, y: base + amp * (sin(u * freq * .pi * 2 + ph1) * 0.6 + sin(u * freq * 2.3 * .pi * 2 + ph2) * 0.4))
        }
    }

    func fillUnder(_ pts: [CGPoint], _ color: CGColor) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -2))
        p.addLines(between: pts)
        p.addLine(to: CGPoint(x: W, y: -2))
        p.closeSubpath()
        ctx.addPath(p)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    func fillUnderGradient(_ pts: [CGPoint], top: UInt32, bottom: UInt32, y0: CGFloat, y1: CGFloat) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -2))
        p.addLines(between: pts)
        p.addLine(to: CGPoint(x: W, y: -2))
        p.closeSubpath()
        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [hex(bottom), hex(top)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    func snowcaps(_ pts: [CGPoint], snowline: CGFloat, color: CGColor) {
        let p = CGMutablePath()
        p.move(to: pts[0])
        p.addLines(between: pts)
        for pt in pts.reversed() {
            let depth = max(0, pt.y - snowline) * rng.r(0.45, 0.8)
            p.addLine(to: CGPoint(x: pt.x, y: pt.y - depth))
        }
        p.closeSubpath()
        ctx.addPath(p)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    func pine(x: CGFloat, base: CGFloat, h: CGFloat, color: CGColor, snow: CGColor?) {
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: x - h * 0.025, y: base, width: h * 0.05, height: h * 0.15))
        let tiers = 5
        for i in 0..<tiers {
            let f = CGFloat(i) / CGFloat(tiers)
            let y0 = base + h * 0.1 + f * h * 0.66
            let w = h * 0.56 * (1 - f * 0.78)
            let top = y0 + h * 0.34
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x - w / 2, y: y0))
            p.addQuadCurve(to: CGPoint(x: x + w / 2, y: y0), control: CGPoint(x: x, y: y0 - h * 0.04))
            p.addLine(to: CGPoint(x: x, y: top))
            p.closeSubpath()
            ctx.addPath(p)
            ctx.setFillColor(color)
            ctx.fillPath()
            if let s = snow {
                let c = CGMutablePath()
                c.move(to: CGPoint(x: x - w * 0.3, y: y0 + h * 0.13))
                c.addQuadCurve(to: CGPoint(x: x + w * 0.26, y: y0 + h * 0.15), control: CGPoint(x: x, y: y0 + h * 0.09))
                c.addLine(to: CGPoint(x: x, y: top))
                c.closeSubpath()
                ctx.addPath(c)
                ctx.setFillColor(s)
                ctx.fillPath()
            }
        }
    }

    func forest(base: [CGPoint], count: Int, hMin: CGFloat, hMax: CGFloat, color: CGColor, snow: CGColor?) {
        for _ in 0..<count {
            let x = rng.r(-20, W + 20)
            let i = min(base.count - 1, max(0, Int(x / W * CGFloat(base.count - 1))))
            pine(x: x, base: base[i].y - 6 * k, h: rng.r(hMin, hMax), color: color, snow: snow)
        }
    }

    func house(x: CGFloat, base: CGFloat, w: CGFloat, h: CGFloat, wall: UInt32, roof: UInt32, lit: Bool) {
        ctx.setFillColor(hex(wall))
        ctx.fill(CGRect(x: x, y: base, width: w, height: h))
        let rh = w * 0.45
        let r = poly([CGPoint(x: x - w * 0.1, y: base + h), CGPoint(x: x + w * 1.1, y: base + h), CGPoint(x: x + w / 2, y: base + h + rh)])
        ctx.addPath(r); ctx.setFillColor(hex(roof)); ctx.fillPath()
        // snow on roof
        let s = CGMutablePath()
        s.move(to: CGPoint(x: x - w * 0.12, y: base + h - 2 * k))
        s.addLine(to: CGPoint(x: x + w / 2, y: base + h + rh + 4 * k))
        s.addLine(to: CGPoint(x: x + w * 1.12, y: base + h - 2 * k))
        s.addQuadCurve(to: CGPoint(x: x + w / 2, y: base + h + rh - 10 * k), control: CGPoint(x: x + w * 0.8, y: base + h + 8 * k))
        s.addQuadCurve(to: CGPoint(x: x - w * 0.12, y: base + h - 2 * k), control: CGPoint(x: x + w * 0.2, y: base + h + 10 * k))
        ctx.addPath(s); ctx.setFillColor(hex(0xf4f7ff)); ctx.fillPath()
        // windows
        let ww = w * 0.2, wh = h * 0.32
        for wx in [x + w * 0.18, x + w * 0.62] where rng.d() < (lit ? 0.85 : 0.3) {
            let r = CGRect(x: wx, y: base + h * 0.38, width: ww, height: wh)
            glow(CGPoint(x: r.midX, y: r.midY), w * 0.5, 0xffc766, 0.35)
            ctx.setFillColor(hex(0xffd98a))
            ctx.fill(r)
            ctx.setFillColor(hex(wall, 0.9))
            ctx.fill(CGRect(x: r.midX - 1 * k, y: r.minY, width: 2 * k, height: r.height))
            ctx.fill(CGRect(x: r.minX, y: r.midY - 1 * k, width: r.width, height: 2 * k))
        }
    }

    func poly(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath(); p.addLines(between: pts); p.closeSubpath(); return p
    }

    func smoke(from p: CGPoint) {
        var c = p
        for i in 0..<9 {
            let r = (8 + CGFloat(i) * 5) * k
            ctx.setFillColor(hex(0xdfe3ee, 0.16 - CGFloat(i) * 0.014))
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            c.x += rng.r(4, 14) * k
            c.y += rng.r(14, 22) * k
        }
    }

    func snowField(_ pts: [CGPoint], top: UInt32, bottom: UInt32) {
        let maxY = pts.map(\.y).max() ?? 0
        fillUnderGradient(pts, top: top, bottom: bottom, y0: 0, y1: maxY)
        // soft drift highlights
        for _ in 0..<6 {
            let x = rng.r(0, W), y = rng.r(0, maxY * 0.7)
            ctx.saveGState()
            ctx.setFillColor(hex(0xffffff, 0.05))
            ctx.fillEllipse(in: CGRect(x: x - 300 * k, y: y - 30 * k, width: 600 * k, height: 60 * k))
            ctx.restoreGState()
        }
    }

    func groundSparkles(maxY: CGFloat) {
        for _ in 0..<500 {
            let x = rng.r(0, W), y = rng.r(0, maxY)
            let s = rng.r(0.4, 1.4) * k
            ctx.setFillColor(hex(0xffffff, rng.r(0.2, 0.7)))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s))
        }
    }

    // MARK: scenes

    func moonlitPines() {
        sky([(0, 0x3a4f82), (0.45, 0x1d2a52), (1, 0x0a1028)])
        stars(700, minY: H * 0.35)
        moon(CGPoint(x: W * 0.74, y: H * 0.76), 70 * k)
        let m1 = ridge(base: H * 0.42, amp: 160 * k)
        fillUnderGradient(m1, top: 0x4a5d8c, bottom: 0x2b3a66, y0: H * 0.2, y1: H * 0.55)
        snowcaps(m1, snowline: H * 0.42, color: hex(0xc9d6f2, 0.85))
        let h1 = hills(base: H * 0.3, amp: 40 * k, freq: 1.3)
        fillUnder(h1, hex(0x7f93c2))
        forest(base: h1, count: 90, hMin: 70 * k, hMax: 140 * k, color: hex(0x243457), snow: hex(0x9fb2db))
        let h2 = hills(base: H * 0.2, amp: 34 * k, freq: 0.9)
        fillUnder(h2, hex(0xa9bbe3))
        forest(base: h2, count: 40, hMin: 140 * k, hMax: 260 * k, color: hex(0x16223f), snow: hex(0xc6d3f0))
        let h3 = hills(base: H * 0.1, amp: 26 * k, freq: 0.7)
        snowField(h3, top: 0xdbe5fb, bottom: 0xa8b9e2)
        glow(CGPoint(x: W * 0.74, y: H * 0.08), 600 * k, 0xffffff, 0.08)
        groundSparkles(maxY: H * 0.12)
    }

    func auroraRidge() {
        sky([(0, 0x0e2a3a), (0.5, 0x081b2b), (1, 0x030812)])
        stars(900, minY: H * 0.3)
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        let bands: [(CGFloat, UInt32, CGFloat)] = [(0.58, 0x3dffa8, 0.42), (0.66, 0x2ad3c8, 0.3), (0.74, 0xa06bff, 0.22)]
        let cs = CGColorSpace(name: CGColorSpace.sRGB)
        for (b, color, alpha) in bands {
            let f1 = rng.r(0.7, 1.5), f2 = rng.r(2, 4), p1 = rng.r(0, 6), p2 = rng.r(0, 6)
            let g = CGGradient(colorsSpace: cs, colors: [hex(color, alpha), hex(color, alpha * 0.35), hex(color, 0)] as CFArray, locations: [0, 0.25, 1])!
            let step = 2 * k
            var x: CGFloat = 0
            while x < W {
                let u = x / W
                let y = H * b + sin(u * .pi * 2 * f1 + p1) * H * 0.07 + sin(u * .pi * 2 * f2 + p2) * H * 0.025
                let len = H * (0.14 + 0.09 * sin(u * .pi * 2 * f2 * 1.7 + p1))
                let fade = 0.55 + 0.45 * sin(u * .pi * 2 * 3.1 + p2)
                ctx.saveGState()
                ctx.setAlpha(fade)
                ctx.clip(to: CGRect(x: x, y: y, width: step + 0.5, height: len))
                ctx.drawLinearGradient(g, start: CGPoint(x: x, y: y), end: CGPoint(x: x, y: y + len), options: [])
                ctx.restoreGState()
                x += step
            }
        }
        ctx.restoreGState()
        let m1 = ridge(base: H * 0.38, amp: 220 * k, rough: 0.55)
        fillUnderGradient(m1, top: 0x2a3f52, bottom: 0x16232f, y0: H * 0.22, y1: H * 0.55)
        snowcaps(m1, snowline: H * 0.36, color: hex(0xbfe8e0, 0.8))
        let m2 = ridge(base: H * 0.3, amp: 120 * k, rough: 0.5)
        fillUnderGradient(m2, top: 0x1c2c3a, bottom: 0x0d1820, y0: H * 0.22, y1: H * 0.45)
        snowcaps(m2, snowline: H * 0.29, color: hex(0x9fd4cc, 0.65))
        // frozen lake with reflected glow
        ctx.setFillColor(hex(0x0b2230))
        ctx.fill(CGRect(x: 0, y: H * 0.12, width: W, height: H * 0.14))
        band(y0: H * 0.26, y1: H * 0.12, color: 0x3dffa8, a0: 0.18, a1: 0)
        for _ in 0..<40 {
            let y = rng.r(H * 0.13, H * 0.25), x = rng.r(0, W), w = rng.r(80, 400) * k
            ctx.setFillColor(hex(0xbff7e6, rng.r(0.04, 0.12)))
            ctx.fill(CGRect(x: x, y: y, width: w, height: 1.5 * k))
        }
        let shore = hills(base: H * 0.13, amp: 14 * k, freq: 1.6)
        fillUnder(shore, hex(0x0a141c))
        forest(base: shore, count: 70, hMin: 60 * k, hMax: 180 * k, color: hex(0x050b10), snow: hex(0x5f8b86, 0.8))
        let front = hills(base: H * 0.07, amp: 20 * k, freq: 0.8)
        snowField(front, top: 0x9fc9c4, bottom: 0x5f8b8f)
        groundSparkles(maxY: H * 0.08)
    }

    func cabinDusk() {
        sky([(0, 0xf6b48a), (0.3, 0xd9879a), (0.65, 0x6f5a9a), (1, 0x2a2a5c)])
        stars(220, minY: H * 0.7, maxA: 0.6)
        glow(CGPoint(x: W * 0.3, y: H * 0.36), 700 * k, 0xffd6a0, 0.35)
        let m1 = ridge(base: H * 0.42, amp: 180 * k)
        fillUnderGradient(m1, top: 0x8c7fb8, bottom: 0x6f6aa3, y0: H * 0.3, y1: H * 0.6)
        snowcaps(m1, snowline: H * 0.41, color: hex(0xf6dcea, 0.85))
        let h1 = hills(base: H * 0.3, amp: 36 * k, freq: 1.1)
        fillUnder(h1, hex(0xb9a8d6))
        forest(base: h1, count: 80, hMin: 60 * k, hMax: 120 * k, color: hex(0x4e4479), snow: hex(0xd8c8ea))
        let h2 = hills(base: H * 0.18, amp: 22 * k, freq: 0.6)
        snowField(h2, top: 0xf2e2f0, bottom: 0xc4b3df)
        // cabin
        let cx = W * 0.6, cb = H * 0.17, cw = 300 * k, ch = 170 * k
        glow(CGPoint(x: cx + cw / 2, y: cb + 40 * k), 420 * k, 0xffb35c, 0.3)
        ctx.setFillColor(hex(0x5a3426))
        ctx.fill(CGRect(x: cx, y: cb, width: cw, height: ch))
        ctx.setFillColor(hex(0x472819))
        for i in stride(from: CGFloat(0), to: ch, by: 18 * k) { ctx.fill(CGRect(x: cx, y: cb + i, width: cw, height: 3 * k)) }
        ctx.setFillColor(hex(0x3a2016))
        ctx.fill(CGRect(x: cx + cw * 0.72, y: cb + ch + 40 * k, width: 34 * k, height: 110 * k))
        let roof = poly([CGPoint(x: cx - 40 * k, y: cb + ch), CGPoint(x: cx + cw + 40 * k, y: cb + ch), CGPoint(x: cx + cw / 2, y: cb + ch + 130 * k)])
        ctx.addPath(roof); ctx.setFillColor(hex(0x3b2a3e)); ctx.fillPath()
        let snow = CGMutablePath()
        snow.move(to: CGPoint(x: cx - 46 * k, y: cb + ch - 6 * k))
        snow.addLine(to: CGPoint(x: cx + cw / 2, y: cb + ch + 142 * k))
        snow.addLine(to: CGPoint(x: cx + cw + 46 * k, y: cb + ch - 6 * k))
        snow.addQuadCurve(to: CGPoint(x: cx + cw / 2, y: cb + ch + 100 * k), control: CGPoint(x: cx + cw * 0.85, y: cb + ch + 20 * k))
        snow.addQuadCurve(to: CGPoint(x: cx - 46 * k, y: cb + ch - 6 * k), control: CGPoint(x: cx + cw * 0.15, y: cb + ch + 24 * k))
        ctx.addPath(snow); ctx.setFillColor(hex(0xfbf1f7)); ctx.fillPath()
        ctx.setFillColor(hex(0xfbf1f7))
        ctx.fill(CGRect(x: cx + cw * 0.72 - 4 * k, y: cb + ch + 146 * k, width: 42 * k, height: 12 * k))
        smoke(from: CGPoint(x: cx + cw * 0.72 + 17 * k, y: cb + ch + 170 * k))
        for wx in [cx + 40 * k, cx + cw - 110 * k] {
            let r = CGRect(x: wx, y: cb + 60 * k, width: 70 * k, height: 62 * k)
            glow(CGPoint(x: r.midX, y: r.midY), 140 * k, 0xffb85c, 0.45)
            ctx.setFillColor(hex(0xffcf73)); ctx.fill(r)
            ctx.setFillColor(hex(0x3a2016))
            ctx.fill(CGRect(x: r.midX - 2 * k, y: r.minY, width: 4 * k, height: r.height))
            ctx.fill(CGRect(x: r.minX, y: r.midY - 2 * k, width: r.width, height: 4 * k))
        }
        ctx.setFillColor(hex(0x2b170f))
        ctx.fill(CGRect(x: cx + cw / 2 - 28 * k, y: cb, width: 56 * k, height: 100 * k))
        // drifts in front of the cabin
        let d = hills(base: H * 0.14, amp: 14 * k, freq: 2.2)
        snowField(d, top: 0xfbeef4, bottom: 0xd6c4e6)
        glow(CGPoint(x: cx + cw / 2, y: H * 0.1), 260 * k, 0xffb35c, 0.18)
        forest(base: hills(base: H * 0.05, amp: 10 * k, freq: 1), count: 8, hMin: 260 * k, hMax: 420 * k, color: hex(0x2a2346), snow: hex(0xcdbfe3))
        groundSparkles(maxY: H * 0.14)
    }

    func village() {
        sky([(0, 0x6d8fd0), (0.4, 0x3e5ea8), (1, 0x14214f)])
        stars(400, minY: H * 0.5, maxA: 0.7)
        moon(CGPoint(x: W * 0.18, y: H * 0.8), 46 * k)
        let m1 = ridge(base: H * 0.44, amp: 140 * k)
        fillUnderGradient(m1, top: 0x5f78b8, bottom: 0x4a62a2, y0: H * 0.3, y1: H * 0.58)
        snowcaps(m1, snowline: H * 0.42, color: hex(0xd8e2fb, 0.8))
        let h1 = hills(base: H * 0.3, amp: 30 * k, freq: 1.2)
        fillUnder(h1, hex(0x9fb2e2))
        forest(base: h1, count: 60, hMin: 50 * k, hMax: 100 * k, color: hex(0x2d3f74), snow: hex(0xc3d0f2))
        let streetY = H * 0.2
        let h2 = hills(base: streetY, amp: 10 * k, freq: 0.5)
        fillUnder(h2, hex(0xc4d1f2))
        // houses
        var x: CGFloat = -40 * k
        let walls: [UInt32] = [0x7a4a4a, 0x55607e, 0x7b6a4e, 0x4f6b6b, 0x8a5a3a, 0x5d4f78]
        let roofs: [UInt32] = [0x3b2a3a, 0x2e3550, 0x463a2c, 0x2c3d3d]
        var houses: [(CGFloat, CGFloat, CGFloat)] = []
        while x < W {
            let w = rng.r(110, 200) * k, h = rng.r(100, 190) * k
            if rng.d() < 0.08 {
                // church
                ctx.setFillColor(hex(0x6e7593))
                ctx.fill(CGRect(x: x, y: streetY - 10 * k, width: 120 * k, height: 200 * k))
                ctx.fill(CGRect(x: x + 35 * k, y: streetY + 190 * k, width: 50 * k, height: 120 * k))
                ctx.addPath(poly([CGPoint(x: x + 28 * k, y: streetY + 310 * k), CGPoint(x: x + 92 * k, y: streetY + 310 * k), CGPoint(x: x + 60 * k, y: streetY + 430 * k)]))
                ctx.setFillColor(hex(0x3a3f5e)); ctx.fillPath()
                ctx.setFillColor(hex(0xffd98a))
                ctx.fillEllipse(in: CGRect(x: x + 45 * k, y: streetY + 230 * k, width: 30 * k, height: 30 * k))
                x += 130 * k
                continue
            }
            house(x: x, base: streetY - 10 * k, w: w, h: h, wall: walls[Int(rng.d() * 6) % 6], roof: roofs[Int(rng.d() * 4) % 4], lit: true)
            houses.append((x, w, h))
            x += w + rng.r(20, 60) * k
        }
        // string lights between rooftops
        for i in 0..<(max(houses.count, 1) - 1) {
            let a = houses[i], b = houses[i + 1]
            let p0 = CGPoint(x: a.0 + a.1, y: streetY - 10 * k + a.2), p1 = CGPoint(x: b.0, y: streetY - 10 * k + b.2)
            let sag = 30 * k
            for j in 0...10 {
                let u = CGFloat(j) / 10
                let pt = CGPoint(x: p0.x + (p1.x - p0.x) * u, y: p0.y + (p1.y - p0.y) * u - sin(u * .pi) * sag)
                let c: UInt32 = [0xff6b6b, 0xffd166, 0x6bd6ff, 0x9bff8a][j % 4]
                glow(pt, 10 * k, c, 0.6)
                ctx.setFillColor(hex(c))
                ctx.fillEllipse(in: CGRect(x: pt.x - 2.5 * k, y: pt.y - 2.5 * k, width: 5 * k, height: 5 * k))
            }
        }
        let front = hills(base: H * 0.1, amp: 12 * k, freq: 0.9)
        snowField(front, top: 0xe3eafc, bottom: 0xb3c3ea)
        forest(base: front, count: 6, hMin: 220 * k, hMax: 340 * k, color: hex(0x1a2850), snow: hex(0xd2ddf7))
        groundSparkles(maxY: H * 0.12)
    }

    func mistyForest() {
        sky([(0, 0xdfe6ee), (0.5, 0xb7c4d4), (1, 0x8796ab)])
        glow(CGPoint(x: W * 0.55, y: H * 0.62), 900 * k, 0xffffff, 0.35)
        let layers: [(CGFloat, UInt32, CGFloat, CGFloat, Int)] = [
            (0.5, 0xa9b7c8, 50, 90, 140), (0.4, 0x8d9db2, 70, 130, 120), (0.3, 0x6f8199, 100, 180, 100),
            (0.2, 0x51637c, 140, 260, 70), (0.1, 0x33445c, 220, 420, 30),
        ]
        for (base, col, hMin, hMax, n) in layers {
            let h = hills(base: H * base, amp: 18 * k, freq: 1.1)
            fillUnder(h, hex(col))
            forest(base: h, count: n, hMin: hMin * k, hMax: hMax * k, color: hex(col), snow: hex(0xf0f4f8, 0.75))
            band(y0: H * base + 120 * k, y1: H * base - 60 * k, color: 0xe6ecf3, a0: 0, a1: 0.45)
        }
        let front = hills(base: H * 0.05, amp: 10 * k, freq: 0.8)
        snowField(front, top: 0xeef2f7, bottom: 0xc5d0dd)
        groundSparkles(maxY: H * 0.07)
    }
}
