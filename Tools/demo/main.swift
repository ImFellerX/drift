// Renders docs/demo.gif: the real Drift snow engine, driven offscreen by a script,
// over a staged desktop (wallpaper, two mock windows, a Dock, a cursor).
// Build & run with Tools/make-demo.sh.
import AppKit
import SpriteKit
import Metal
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/demo.gif"

// Stage
let W = 1000, H = 625            // scene size in points (rendered 1:1)
let OW = 800, OH = 500           // GIF size
let fps = 15.0
let steps = 4                    // simulation steps per GIF frame
let duration = 14.0

var simTime: TimeInterval = 1000
var cursor = CGPoint(x: 760, y: 560)
var buttonDown = false
Env.now = { simTime }
Env.mouseLocation = { cursor }
Env.mouseButtonDown = { buttonDown }

let settings = Settings.shared
settings.amount = 0.75
settings.wind = 0.3
settings.flakeSize = 1.0
settings.accumulate = true
settings.fox = true
settings.autoPlough = false
settings.santa = false

let screen = CGRect(x: 0, y: 0, width: W, height: H)
let dock = CGRect(x: 240, y: 6, width: 520, height: 58)
var winA = CGRect(x: 70, y: 250, width: 430, height: 270)
var winB = CGRect(x: 470, y: 150, width: 420, height: 290)

let tracker = WindowTracker()
func pushWindows() {
    // front to back
    tracker.set(windows: [TrackedWindow(id: 2, frame: winB), TrackedWindow(id: 1, frame: winA)], dockFrame: dock, time: simTime)
}
pushWindows()

let scene = SnowScene(size: screen.size, screenFrame: screen,
                      visibleFrame: CGRect(x: 0, y: 70, width: W, height: H - 94),
                      tracker: tracker, isMain: true)
scene.scaleMode = .fill

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { fatalError("Metal unavailable") }
let renderer = SKRenderer(device: device)
renderer.scene = scene
let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
td.usage = [.renderTarget, .shaderRead]
td.storageMode = .shared
let tex = device.makeTexture(descriptor: td)!
let rp = MTLRenderPassDescriptor()
rp.colorAttachments[0].texture = tex
rp.colorAttachments[0].loadAction = .clear
rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
rp.colorAttachments[0].storeAction = .store

func step(_ dt: Double) {
    simTime += dt
    pushWindows()
    renderer.update(atTime: simTime)
}

// Warm up: let snow pile up for a couple of simulated minutes.
for _ in 0..<(150 * 60) { step(1.0 / 60) }

// Background art
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func makeContext(_ w: Int, _ h: Int) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
}
let wallpaper: CGImage = {
    let c = makeContext(W, H)
    Painter(ctx: c, W: CGFloat(W), H: CGFloat(H), seed: "moonlit-pines".unicodeScalars.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1.value) }).moonlitPines()
    return c.makeImage()!
}()

func rounded(_ r: CGRect, _ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }

func drawWindow(_ c: CGContext, _ f: CGRect, dark: Bool, kind: Int) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: hex(0x000000, 0.45))
    c.addPath(rounded(f, 11))
    c.setFillColor(dark ? hex(0x23262d) : hex(0xf6f6f7))
    c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(rounded(f, 11)); c.clip()
    // title bar
    c.setFillColor(dark ? hex(0x2d3038) : hex(0xe9e9ec))
    c.fill(CGRect(x: f.minX, y: f.maxY - 30, width: f.width, height: 30))
    for (i, col) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
        c.setFillColor(hex(UInt32(col)))
        c.fillEllipse(in: CGRect(x: f.minX + 13 + CGFloat(i) * 19, y: f.maxY - 21, width: 12, height: 12))
    }
    let ink = dark ? hex(0xffffff, 0.14) : hex(0x000000, 0.1)
    if kind == 0 {
        // notes: sidebar + text lines
        c.setFillColor(dark ? hex(0x1c1e24) : hex(0xececef))
        c.fill(CGRect(x: f.minX, y: f.minY, width: 120, height: f.height - 30))
        c.setFillColor(ink)
        for i in 0..<6 { c.fill(CGRect(x: f.minX + 14, y: f.maxY - 58 - CGFloat(i) * 26, width: 86, height: 9)) }
        for i in 0..<8 {
            let w = CGFloat([250, 270, 210, 260, 180, 240, 265, 150][i])
            c.fill(CGRect(x: f.minX + 140, y: f.maxY - 62 - CGFloat(i) * 24, width: min(w, f.width - 160), height: 9))
        }
        c.setFillColor(dark ? hex(0xffffff, 0.5) : hex(0x000000, 0.55))
        c.fill(CGRect(x: f.minX + 140, y: f.maxY - 46, width: 150, height: 12))
    } else {
        // photos grid
        let cols: [UInt32] = [0x5b8def, 0xf2a65a, 0x7cc4a4, 0xe46f8a, 0xa78bfa, 0x6ec6e8, 0xf4d35e, 0x8fbf6a, 0xef8354, 0x9aa5f5, 0x5fd0b0, 0xf28fad]
        let pad: CGFloat = 12, cw = (f.width - pad * 5) / 4, ch = (f.height - 30 - pad * 4) / 3
        for r in 0..<3 { for k in 0..<4 {
            let rect = CGRect(x: f.minX + pad + CGFloat(k) * (cw + pad), y: f.minY + pad + CGFloat(r) * (ch + pad), width: cw, height: ch)
            c.addPath(rounded(rect, 6))
            c.setFillColor(hex(cols[(r * 4 + k) % cols.count], 0.85))
            c.fillPath()
        } }
    }
    c.restoreGState()
}

func drawDock(_ c: CGContext) {
    let shelf = dock.insetBy(dx: -8, dy: -4)
    c.addPath(rounded(shelf, 18))
    c.setFillColor(hex(0xffffff, 0.22))
    c.fillPath()
    c.addPath(rounded(shelf, 18))
    c.setStrokeColor(hex(0xffffff, 0.35)); c.setLineWidth(1); c.strokePath()
    let icons: [(UInt32, UInt32)] = [(0x3aa0ff, 0x1166dd), (0xffffff, 0xd8d8de), (0x55d36b, 0x1e9e3f), (0xff9f43, 0xee5a24),
                                     (0xa55eea, 0x6c3fc4), (0x2d3436, 0x111111), (0xfeca57, 0xf39c12), (0x48dbfb, 0x0abde3)]
    let size: CGFloat = 46, gap = (dock.width - size * CGFloat(icons.count)) / CGFloat(icons.count + 1)
    for (i, ic) in icons.enumerated() {
        let r = CGRect(x: dock.minX + gap + CGFloat(i) * (size + gap), y: dock.minY + 6, width: size, height: size)
        c.saveGState()
        c.addPath(rounded(r, 11)); c.clip()
        let g = CGGradient(colorsSpace: cs, colors: [hex(ic.0), hex(ic.1)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
        c.restoreGState()
    }
}

func drawMenuBar(_ c: CGContext) {
    c.setFillColor(hex(0x0b1022, 0.55))
    c.fill(CGRect(x: 0, y: H - 24, width: W, height: 24))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]
    ("Drift" as NSString).draw(at: CGPoint(x: 16, y: CGFloat(H) - 19), withAttributes: attrs)
    let light: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white]
    ("❄︎     Tue 9:41" as NSString).draw(at: CGPoint(x: CGFloat(W) - 130, y: CGFloat(H) - 19), withAttributes: light)
    NSGraphicsContext.restoreGraphicsState()
}

func drawCursor(_ c: CGContext, _ p: CGPoint, pressed: Bool) {
    let s: CGFloat = pressed ? 0.9 : 1
    let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: -21), CGPoint(x: 5, y: -16), CGPoint(x: 9, y: -24),
               CGPoint(x: 12.5, y: -22.5), CGPoint(x: 8.5, y: -15), CGPoint(x: 15, y: -15)]
    let path = CGMutablePath()
    path.addLines(between: pts.map { CGPoint(x: p.x + $0.x * s, y: p.y + $0.y * s) })
    path.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: hex(0x000000, 0.5))
    c.addPath(path); c.setFillColor(hex(0x000000)); c.fillPath()
    c.restoreGState()
    c.addPath(path); c.setStrokeColor(hex(0xffffff)); c.setLineWidth(1.6); c.setLineJoin(.round); c.strokePath()
}

func snowLayer() -> CGImage {
    let cb = queue.makeCommandBuffer()!
    renderer.render(withViewport: CGRect(x: 0, y: 0, width: W, height: H), commandBuffer: cb, renderPassDescriptor: rp)
    cb.commit()
    cb.waitUntilCompleted()
    let c = makeContext(W, H)
    tex.getBytes(c.data!, bytesPerRow: c.bytesPerRow, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
    return c.makeImage()!
}

func frame() -> CGImage {
    let c = makeContext(OW, OH)
    c.interpolationQuality = .high
    c.scaleBy(x: CGFloat(OW) / CGFloat(W), y: CGFloat(OH) / CGFloat(H))
    let full = CGRect(x: 0, y: 0, width: W, height: H)
    c.draw(wallpaper, in: full)
    drawMenuBar(c)
    drawDock(c)
    drawWindow(c, winA, dark: true, kind: 0)
    drawWindow(c, winB, dark: false, kind: 1)
    c.draw(snowLayer(), in: full)
    drawCursor(c, cursor, pressed: buttonDown)
    return c.makeImage()!
}

// Script helpers
func ease(_ x: Double) -> CGFloat { let t = max(0, min(1, x)); return CGFloat(t * t * (3 - 2 * t)) }
func lerp(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
func seg(_ t: Double, _ t0: Double, _ t1: Double) -> CGFloat { ease((t - t0) / (t1 - t0)) }

let scoopAt = CGPoint(x: 230, y: winA.maxY + 6)
let flingFrom = CGPoint(x: 420, y: 590), flingTo = CGPoint(x: 640, y: 470)
let titleB = CGPoint(x: winB.midX, y: winB.maxY - 15)
let baseB = winB
var events = Set<String>()
func once(_ name: String, _ cond: Bool, _ f: () -> Void) {
    if cond && !events.contains(name) { events.insert(name); f() }
}

let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.gif.identifier as CFString, Int(duration * fps), nil)!
CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / fps]] as CFDictionary

let start = 0.0
var t = 0.0
let dt = 1.0 / (fps * Double(steps))
var frameCount = 0
scene.sendSanta()
while t < duration {
    for _ in 0..<steps {
        t += dt
        // 0.0–2.0  pointer glides to the snow on the dark window
        if t < 2.0 { cursor = lerp(CGPoint(x: 760, y: 560), scoopAt, seg(t, 0.3, 1.9)) }
        // 2.0      scoop a snowball
        once("scoop", t >= 2.0) { buttonDown = true; scene.pointerDown(at: scoopAt) }
        // 2.0–3.0  carry it up, then fling it
        if t >= 2.0 && t < 2.8 { cursor = lerp(scoopAt, flingFrom, seg(t, 2.0, 2.8)) }
        if t >= 2.8 && t < 2.95 { cursor = lerp(flingFrom, flingTo, CGFloat((t - 2.8) / 0.15)) }
        once("release", t >= 2.95) { buttonDown = false }
        // 3.3–4.3  move to the light window's title bar
        if t >= 3.3 && t < 4.3 { cursor = lerp(flingTo, titleB, seg(t, 3.3, 4.3)) }
        once("grab", t >= 4.4) { buttonDown = true }
        // 4.4–5.6  shake the window: its snow flies off
        if t >= 4.4 && t < 5.6 {
            let dx = CGFloat(sin((t - 4.4) * 2 * .pi * 3.2)) * 55 * CGFloat(min(1, (5.6 - t) / 0.3))
            winB.origin.x = baseB.minX + dx
            cursor = CGPoint(x: titleB.x + dx, y: titleB.y)
        }
        once("drop", t >= 5.6) { winB = baseB; buttonDown = false }
        // 6.0      build a snowman
        once("snowman", t >= 6.0) { scene.buildSnowman() }
        // 6.0–9.0  pointer drifts toward the fox, then pets it
        if t >= 6.0, t < 9.0, let fp = scene.foxPosition {
            cursor = lerp(CGPoint(x: titleB.x, y: titleB.y), CGPoint(x: fp.x, y: fp.y + 18), seg(t, 6.5, 8.8))
        }
        once("pet", t >= 9.0) {
            if let fp = scene.foxPosition { cursor = CGPoint(x: fp.x, y: fp.y + 18); scene.pointerDown(at: cursor) }
        }
        // 9.6      call the snowplough
        once("plough", t >= 9.6) { scene.callPlough() }
        if t >= 10, t < 13.5 { cursor = lerp(cursor, CGPoint(x: 860, y: 330), 0.02) }
        step(dt)
    }
    CGImageDestinationAddImage(dest, frame(), frameProps)
    frameCount += 1
}
guard CGImageDestinationFinalize(dest) else { fatalError("GIF write failed") }
print("Wrote \(outPath): \(frameCount) frames")
