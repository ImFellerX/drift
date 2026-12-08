import SpriteKit

// MARK: - Helpers

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

func shape(_ path: CGPath, fill: NSColor, stroke: NSColor = .clear, line: CGFloat = 0) -> SKShapeNode {
    let n = SKShapeNode(path: path)
    n.fillColor = fill
    n.strokeColor = stroke
    n.lineWidth = line
    n.isAntialiased = true
    return n
}

func poly(_ pts: [CGPoint]) -> CGPath {
    let p = CGMutablePath()
    p.addLines(between: pts)
    p.closeSubpath()
    return p
}

func ellipse(_ w: CGFloat, _ h: CGFloat, at c: CGPoint = .zero, fill: NSColor) -> SKShapeNode {
    let n = SKShapeNode(ellipseOf: CGSize(width: w, height: h))
    n.position = c
    n.fillColor = fill
    n.strokeColor = .clear
    return n
}

func randf(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a < b ? CGFloat.random(in: a...b) : a }

enum Textures {
    static let flake = softDot(size: 32, hardness: 0.45)
    static let clump = softDot(size: 32, hardness: 0.75)
    static let ball = snowball(size: 128)
    static let sparkle = softDot(size: 24, hardness: 0.2)

    static func softDot(size: Int, hardness: CGFloat) -> SKTexture {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray
            let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, hardness, 1])!
            let c = CGPoint(x: rect.midX, y: rect.midY)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: rect.width / 2, options: [])
            return true
        }
        return SKTexture(image: img)
    }

    static func snowball(size: Int) -> SKTexture {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let r = rect.insetBy(dx: 2, dy: 2)
            ctx.addEllipse(in: r)
            ctx.clip()
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                          CGColor(red: 0.95, green: 0.97, blue: 1, alpha: 1),
                          CGColor(red: 0.74, green: 0.81, blue: 0.92, alpha: 1)] as CFArray
            let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 0.45, 1])!
            let hi = CGPoint(x: r.midX - r.width * 0.18, y: r.midY + r.height * 0.2)
            ctx.drawRadialGradient(g, startCenter: hi, startRadius: 0, endCenter: CGPoint(x: r.midX, y: r.midY), endRadius: r.width * 0.56, options: [.drawsAfterEndLocation])
            // snowy speckle texture
            for _ in 0..<40 {
                let x = CGFloat.random(in: r.minX...r.maxX), y = CGFloat.random(in: r.minY...r.maxY)
                ctx.setFillColor(CGColor(red: 0.8, green: 0.86, blue: 0.95, alpha: 0.35))
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
            }
            return true
        }
        return SKTexture(image: img)
    }
}

// MARK: - Snowball / Snowman

enum SurfKind: Equatable {
    case window(CGWindowID)
    case dock
    case ground
    var isBottom: Bool { if case .window = self { return false }; return true }
}

final class Ball {
    enum State { case held, flying, resting }
    let node: SKSpriteNode
    var r: CGFloat
    var pos: CGPoint
    var vel = CGVector.zero
    var state: State = .flying
    var spin: CGFloat = 0

    init(r: CGFloat, pos: CGPoint) {
        self.r = r
        self.pos = pos
        node = SKSpriteNode(texture: Textures.ball)
        node.size = CGSize(width: r * 2, height: r * 2)
        node.position = pos
        node.zPosition = 5
    }

    func setRadius(_ nr: CGFloat, animated: Bool) {
        r = nr
        if animated {
            node.run(SKAction.resize(toWidth: nr * 2, height: nr * 2, duration: 0.35))
        } else {
            node.size = CGSize(width: nr * 2, height: nr * 2)
        }
    }
}

final class Stack {
    var balls: [Ball]
    var surface: SurfKind
    var relX: CGFloat
    var isSnowman = false
    var builtAt: TimeInterval
    var decorations: [SKNode] = []

    init(ball: Ball, surface: SurfKind, relX: CGFloat, now: TimeInterval) {
        balls = [ball]
        self.surface = surface
        self.relX = relX
        builtAt = now
    }

    /// Turn 3 stacked balls into a snowman: scarf, carrot nose, coal eyes, stick arms.
    func becomeSnowman() {
        isSnowman = true
        let base = min(max(balls[0].r, 15), 24)
        balls[0].setRadius(base, animated: true)
        balls[1].setRadius(base * 0.74, animated: true)
        balls[2].setRadius(base * 0.54, animated: true)
        let mid = balls[1], head = balls[2]
        let mr = base * 0.74, hr = base * 0.54
        let coal = rgb(0.12, 0.12, 0.14)

        let face = SKNode()
        for sx in [-1.0, 1.0] as [CGFloat] {
            face.addChild(ellipse(hr * 0.2, hr * 0.22, at: CGPoint(x: sx * hr * 0.3 + hr * 0.08, y: hr * 0.22), fill: coal))
        }
        let carrot = shape(poly([CGPoint(x: hr * 0.1, y: hr * 0.06), CGPoint(x: hr * 1.05, y: -hr * 0.08), CGPoint(x: hr * 0.1, y: -hr * 0.18)]),
                           fill: rgb(0.96, 0.5, 0.12))
        face.addChild(carrot)
        for i in 0..<5 {
            let a = CGFloat.pi * (1.2 + 0.15 * CGFloat(i))
            face.addChild(ellipse(hr * 0.09, hr * 0.09, at: CGPoint(x: cos(a) * hr * 0.52 + hr * 0.08, y: sin(a) * hr * 0.52 + hr * 0.05), fill: coal))
        }
        face.zPosition = 1
        head.node.addChild(face)

        let body = SKNode()
        let red = rgb(0.84, 0.16, 0.2)
        let scarf = SKShapeNode(rect: CGRect(x: -mr * 0.72, y: mr * 0.62, width: mr * 1.44, height: max(4, mr * 0.28)), cornerRadius: 2.5)
        scarf.fillColor = red; scarf.strokeColor = .clear
        let tail = SKShapeNode(rect: CGRect(x: 0, y: -mr * 0.55, width: max(4, mr * 0.26), height: mr * 0.62), cornerRadius: 2)
        tail.fillColor = rgb(0.76, 0.12, 0.17); tail.strokeColor = .clear
        tail.position = CGPoint(x: -mr * 0.35, y: mr * 0.72)
        tail.zRotation = -0.18
        body.addChild(tail)
        body.addChild(scarf)
        for (i, y) in [mr * 0.15, -mr * 0.25].enumerated() {
            body.addChild(ellipse(mr * 0.16, mr * 0.16, at: CGPoint(x: mr * 0.05 * CGFloat(i), y: y), fill: coal))
        }
        let stick = rgb(0.38, 0.24, 0.13)
        for sx in [-1.0, 1.0] as [CGFloat] {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: sx * mr * 0.8, y: mr * 0.1))
            p.addLine(to: CGPoint(x: sx * mr * 1.9, y: mr * 0.7))
            p.move(to: CGPoint(x: sx * mr * 1.55, y: mr * 0.5))
            p.addLine(to: CGPoint(x: sx * mr * 1.7, y: mr * 0.95))
            let arm = SKShapeNode(path: p)
            arm.strokeColor = stick; arm.lineWidth = 2; arm.lineCap = .round
            arm.zPosition = -1
            body.addChild(arm)
        }
        body.zPosition = 1
        mid.node.addChild(body)
        decorations = [face, body]
        for d in decorations { d.alpha = 0; d.run(.fadeIn(withDuration: 0.4)) }
    }

    func stripDecorations() {
        for d in decorations { d.removeFromParent() }
        decorations = []
        isSnowman = false
    }
}

// MARK: - Fox

final class Fox {
    enum Mode { case walk, sit, nap, hunt, leap, happy }
    let node = SKNode()
    private let rig = SKNode()
    private let body: SKShapeNode
    private let chest: SKShapeNode
    private var legs: [SKSpriteNode] = []
    private let head = SKNode()
    private let eye: SKShapeNode
    private let eyeShut: SKShapeNode
    private let tail = SKNode()
    var x: CGFloat
    var y: CGFloat = 0
    var dir: CGFloat = 1
    private(set) var mode: Mode = .walk
    var timer: CGFloat = 4
    var targetX: CGFloat
    var phase: CGFloat = 0
    var effectTimer: CGFloat = 0
    weak var huntTarget: Stack?
    var leapFrom = CGPoint.zero
    var leapT: CGFloat = 0

    static let orange = rgb(0.9, 0.46, 0.16)
    static let cream = rgb(0.99, 0.95, 0.88)
    static let dark = rgb(0.2, 0.12, 0.08)

    init(x: CGFloat) {
        self.x = x
        targetX = x
        body = ellipse(38, 16, fill: Fox.orange)
        chest = ellipse(13, 12, fill: Fox.cream)
        eye = ellipse(2.8, 2.8, at: CGPoint(x: 4, y: 2), fill: rgb(0.08, 0.05, 0.04))
        let shut = CGMutablePath()
        shut.move(to: CGPoint(x: 1.5, y: 2.2))
        shut.addQuadCurve(to: CGPoint(x: 6.5, y: 2.2), control: CGPoint(x: 4, y: 0.4))
        eyeShut = SKShapeNode(path: shut)
        eyeShut.strokeColor = rgb(0.08, 0.05, 0.04); eyeShut.lineWidth = 1.2

        node.addChild(rig)
        // tail
        let t1 = ellipse(30, 11, at: CGPoint(x: -12, y: 4), fill: Fox.orange); t1.zRotation = 0.35
        let t2 = ellipse(11, 9, at: CGPoint(x: -25, y: 9), fill: Fox.cream); t2.zRotation = 0.35
        tail.addChild(t1); tail.addChild(t2)
        rig.addChild(tail)
        // legs
        for lx in [-12, -7, 9, 13] as [CGFloat] {
            let l = SKSpriteNode(color: Fox.dark, size: CGSize(width: 3.6, height: 12))
            l.anchorPoint = CGPoint(x: 0.5, y: 1)
            l.position = CGPoint(x: lx, y: 12)
            legs.append(l)
            rig.addChild(l)
        }
        rig.addChild(body)
        rig.addChild(chest)
        // head
        head.addChild(ellipse(17, 15, fill: Fox.orange))
        head.addChild(shape(poly([CGPoint(x: 3, y: 3), CGPoint(x: 16, y: -2.5), CGPoint(x: 3, y: -6)]), fill: Fox.cream))
        head.addChild(ellipse(3.4, 3, at: CGPoint(x: 16, y: -2.5), fill: rgb(0.08, 0.05, 0.04)))
        for ex in [-4.0, 1.5] as [CGFloat] {
            head.addChild(shape(poly([CGPoint(x: ex - 3.5, y: 4), CGPoint(x: ex - 0.5, y: 15), CGPoint(x: ex + 3, y: 5)]), fill: Fox.orange))
            head.addChild(shape(poly([CGPoint(x: ex - 1.6, y: 10), CGPoint(x: ex - 0.5, y: 15), CGPoint(x: ex + 0.9, y: 10.5)]), fill: Fox.dark))
        }
        head.addChild(eye)
        head.addChild(eyeShut)
        rig.addChild(head)
        node.zPosition = 6
        pose(.walk)
    }

    func set(_ m: Mode) {
        mode = m
        pose(m)
    }

    private func pose(_ m: Mode) {
        let all = [body, chest, head, tail] as [SKNode]
        for n in all { n.removeAllActions() }
        func put(_ n: SKNode, _ p: CGPoint, _ r: CGFloat) {
            n.run(.group([.move(to: p, duration: 0.25), .rotate(toAngle: r, duration: 0.25, shortestUnitArc: true)]))
        }
        eye.isHidden = m == .nap
        eyeShut.isHidden = m != .nap
        chest.isHidden = m == .nap
        tail.zPosition = m == .nap ? 3 : 0
        switch m {
        case .walk, .hunt, .leap:
            put(body, CGPoint(x: 0, y: 15), m == .leap ? 0.25 : 0)
            put(chest, CGPoint(x: 14, y: 13), 0)
            put(head, CGPoint(x: 19, y: 22), m == .leap ? 0.2 : 0)
            put(tail, CGPoint(x: -17, y: 16), 0)
            for l in legs { l.isHidden = false; l.position.y = 12 }
        case .sit, .happy:
            put(body, CGPoint(x: -3, y: 13), 0.5)
            put(chest, CGPoint(x: 9, y: 17), 0)
            put(head, CGPoint(x: 12, y: 31), 0)
            put(tail, CGPoint(x: -12, y: 5), -0.35)
            for (i, l) in legs.enumerated() { l.isHidden = i < 2; l.position.y = 13 }
        case .nap:
            put(body, CGPoint(x: 0, y: 8), 0)
            put(head, CGPoint(x: 15, y: 9), -0.25)
            put(tail, CGPoint(x: -10, y: 6), 2.7)
            for l in legs { l.isHidden = true }
        }
    }

    /// Per-frame animation (walking legs, tail wag, breathing).
    func animate(dt: CGFloat, t: CGFloat, moving: Bool, lookAt: CGPoint?) {
        node.xScale = dir
        if moving {
            phase += dt * (mode == .hunt ? 16 : 10)
            for (i, l) in legs.enumerated() {
                l.zRotation = sin(phase + (i % 2 == 0 ? 0 : .pi)) * 0.55
            }
            rig.position.y = abs(sin(phase)) * 1.4
        } else {
            for l in legs { l.zRotation = 0 }
            rig.position.y = mode == .nap ? sin(t * 1.6) * 0.6 : 0
        }
        let wag: CGFloat = mode == .happy ? sin(t * 14) * 0.3 : sin(t * 2.2) * 0.1
        if mode != .nap { tail.zRotation += (wag + (mode == .sit || mode == .happy ? -0.35 : 0) - tail.zRotation) * min(1, dt * 10) }
        if let p = lookAt, mode == .sit || mode == .happy {
            let dx = (p.x - node.position.x) * dir, dy = p.y - (node.position.y + 31)
            let a = max(-0.45, min(0.45, atan2(dy, max(abs(dx), 1)) * 0.6))
            head.zRotation += (a - head.zRotation) * min(1, dt * 6)
        }
    }

    func contains(_ p: CGPoint) -> Bool {
        CGRect(x: node.position.x - 32, y: node.position.y - 2, width: 64, height: 44).contains(p)
    }
}

// MARK: - Snowplough

final class Plough {
    let node = SKNode()
    var x: CGFloat
    let surface: SurfKind
    var carried: CGFloat = 0
    private var wheels: [SKNode] = []
    private let beacon: SKShapeNode

    init(surface: SurfKind, startX: CGFloat) {
        self.surface = surface
        x = startX
        let yellow = rgb(0.98, 0.76, 0.12)
        let bodyN = SKShapeNode(rect: CGRect(x: -20, y: 6, width: 36, height: 13), cornerRadius: 3)
        bodyN.fillColor = yellow; bodyN.strokeColor = rgb(0.7, 0.5, 0.05); bodyN.lineWidth = 1
        let cab = SKShapeNode(rect: CGRect(x: -16, y: 18, width: 17, height: 13), cornerRadius: 2.5)
        cab.fillColor = yellow; cab.strokeColor = rgb(0.7, 0.5, 0.05); cab.lineWidth = 1
        let glass = SKShapeNode(rect: CGRect(x: -6, y: 21, width: 6, height: 7), cornerRadius: 1.5)
        glass.fillColor = rgb(0.62, 0.85, 0.98); glass.strokeColor = .clear
        let blade = shape(poly([CGPoint(x: 17, y: 2), CGPoint(x: 28, y: 0), CGPoint(x: 31, y: 18), CGPoint(x: 22, y: 16)]),
                          fill: rgb(0.62, 0.66, 0.72), stroke: rgb(0.4, 0.43, 0.48), line: 1)
        let arm = SKSpriteNode(color: rgb(0.3, 0.3, 0.33), size: CGSize(width: 8, height: 3))
        arm.position = CGPoint(x: 19, y: 10)
        beacon = ellipse(5, 5, at: CGPoint(x: -8, y: 33), fill: rgb(1, 0.45, 0.1))
        beacon.run(.repeatForever(.sequence([.fadeAlpha(to: 0.25, duration: 0.25), .fadeAlpha(to: 1, duration: 0.25)])))
        for n in [arm, bodyN, cab, glass, blade, beacon] as [SKNode] { node.addChild(n) }
        for wx in [-12, 8] as [CGFloat] {
            let w = SKNode()
            w.addChild(ellipse(12, 12, fill: rgb(0.13, 0.13, 0.15)))
            let hub = SKSpriteNode(color: rgb(0.7, 0.7, 0.74), size: CGSize(width: 8, height: 2))
            w.addChild(hub)
            w.position = CGPoint(x: wx, y: 6)
            node.addChild(w)
            wheels.append(w)
        }
        node.zPosition = 7
    }

    func animate(dt: CGFloat, speed: CGFloat) {
        for w in wheels { w.zRotation -= dt * speed / 6 }
    }
}

// MARK: - Santa's sleigh

func makeSleigh() -> SKNode {
    let n = SKNode()
    let brown = rgb(0.45, 0.28, 0.16)
    // reindeer
    for i in 0..<4 {
        let d = SKNode()
        d.position = CGPoint(x: 70 + CGFloat(i) * 34, y: 6)
        d.addChild(ellipse(24, 10, fill: brown))
        d.addChild(ellipse(9, 8, at: CGPoint(x: 13, y: 7), fill: brown))
        let ant = CGMutablePath()
        ant.move(to: CGPoint(x: 12, y: 10)); ant.addLine(to: CGPoint(x: 10, y: 18)); ant.addLine(to: CGPoint(x: 6, y: 21))
        ant.move(to: CGPoint(x: 10, y: 15)); ant.addLine(to: CGPoint(x: 14, y: 19))
        let a = SKShapeNode(path: ant); a.strokeColor = rgb(0.3, 0.2, 0.12); a.lineWidth = 1.4
        d.addChild(a)
        for (j, lx) in ([-8, -4, 5, 9] as [CGFloat]).enumerated() {
            let l = SKSpriteNode(color: brown, size: CGSize(width: 2.2, height: 9))
            l.anchorPoint = CGPoint(x: 0.5, y: 1)
            l.position = CGPoint(x: lx, y: -2)
            l.run(.repeatForever(.sequence([.rotate(toAngle: j % 2 == 0 ? 0.6 : -0.6, duration: 0.25), .rotate(toAngle: j % 2 == 0 ? -0.4 : 0.4, duration: 0.25)])))
            d.addChild(l)
        }
        if i == 3 {
            let nose = ellipse(4, 4, at: CGPoint(x: 18, y: 6), fill: rgb(1, 0.15, 0.15))
            nose.run(.repeatForever(.sequence([.fadeAlpha(to: 0.5, duration: 0.4), .fadeAlpha(to: 1, duration: 0.4)])))
            d.addChild(nose)
        }
        d.run(.repeatForever(.sequence([.moveBy(x: 0, y: 3, duration: 0.3 + Double(i) * 0.03), .moveBy(x: 0, y: -3, duration: 0.3)])))
        n.addChild(d)
    }
    // reins
    let rein = CGMutablePath()
    rein.move(to: CGPoint(x: 40, y: 18)); rein.addQuadCurve(to: CGPoint(x: 172, y: 12), control: CGPoint(x: 100, y: 0))
    let rn = SKShapeNode(path: rein); rn.strokeColor = rgb(0.85, 0.7, 0.3, 0.8); rn.lineWidth = 1
    n.addChild(rn)
    // sleigh
    let sleigh = CGMutablePath()
    sleigh.move(to: CGPoint(x: -4, y: 4))
    sleigh.addLine(to: CGPoint(x: 44, y: 4))
    sleigh.addQuadCurve(to: CGPoint(x: 52, y: 20), control: CGPoint(x: 54, y: 8))
    sleigh.addLine(to: CGPoint(x: 40, y: 18))
    sleigh.addLine(to: CGPoint(x: 6, y: 26))
    sleigh.addQuadCurve(to: CGPoint(x: -4, y: 4), control: CGPoint(x: -6, y: 14))
    n.addChild(shape(sleigh, fill: rgb(0.8, 0.12, 0.14), stroke: rgb(0.95, 0.78, 0.3), line: 1.2))
    let runner = CGMutablePath()
    runner.move(to: CGPoint(x: -6, y: -2)); runner.addLine(to: CGPoint(x: 48, y: -2)); runner.addQuadCurve(to: CGPoint(x: 54, y: 6), control: CGPoint(x: 56, y: -2))
    let rr = SKShapeNode(path: runner); rr.strokeColor = rgb(0.95, 0.78, 0.3); rr.lineWidth = 1.6
    n.addChild(rr)
    // santa + sack
    n.addChild(ellipse(18, 18, at: CGPoint(x: 4, y: 30), fill: rgb(0.45, 0.3, 0.2)))
    n.addChild(ellipse(16, 18, at: CGPoint(x: 24, y: 28), fill: rgb(0.82, 0.12, 0.15)))
    n.addChild(ellipse(10, 10, at: CGPoint(x: 26, y: 41), fill: rgb(0.98, 0.84, 0.72)))
    n.addChild(ellipse(10, 8, at: CGPoint(x: 28, y: 37), fill: .white))
    n.addChild(shape(poly([CGPoint(x: 20, y: 44), CGPoint(x: 32, y: 45), CGPoint(x: 22, y: 55)]), fill: rgb(0.82, 0.12, 0.15)))
    n.addChild(ellipse(4, 4, at: CGPoint(x: 22, y: 55), fill: .white))
    return n
}

// MARK: - Christmas tree

final class Tree {
    let node = SKNode()
    let relX: CGFloat
    private(set) var ornaments = 0
    private let star: SKShapeNode
    private var tiers: [CGPath] = []
    static let height: CGFloat = 120

    init(relX: CGFloat) {
        self.relX = relX
        let trunk = SKSpriteNode(color: rgb(0.4, 0.25, 0.14), size: CGSize(width: 11, height: 16))
        trunk.anchorPoint = CGPoint(x: 0.5, y: 0)
        node.addChild(trunk)
        let greens = [rgb(0.1, 0.36, 0.22), rgb(0.12, 0.41, 0.25), rgb(0.14, 0.46, 0.28), rgb(0.16, 0.5, 0.3)]
        for i in 0..<4 {
            let w: CGFloat = 92 - CGFloat(i) * 18
            let y0: CGFloat = 12 + CGFloat(i) * 22
            let top: CGFloat = y0 + 40
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -w / 2, y: y0))
            p.addQuadCurve(to: CGPoint(x: w / 2, y: y0), control: CGPoint(x: 0, y: y0 - 6))
            p.addLine(to: CGPoint(x: 0, y: top))
            p.closeSubpath()
            tiers.append(p)
            node.addChild(shape(p, fill: greens[i]))
            // snow on the tier
            let s = CGMutablePath()
            s.move(to: CGPoint(x: -w * 0.24, y: y0 + 20))
            s.addQuadCurve(to: CGPoint(x: w * 0.24, y: y0 + 20), control: CGPoint(x: 0, y: y0 + 14))
            s.addLine(to: CGPoint(x: 0, y: top))
            s.closeSubpath()
            node.addChild(shape(s, fill: NSColor(white: 1, alpha: 0.92)))
        }
        let sp = CGMutablePath()
        for k in 0..<10 {
            let a = CGFloat.pi / 2 + CGFloat(k) * .pi / 5
            let rr: CGFloat = k % 2 == 0 ? 9 : 4
            let pt = CGPoint(x: cos(a) * rr, y: sin(a) * rr)
            if k == 0 { sp.move(to: pt) } else { sp.addLine(to: pt) }
        }
        sp.closeSubpath()
        star = shape(sp, fill: rgb(1, 0.85, 0.25), stroke: rgb(1, 0.95, 0.6), line: 0.8)
        star.position = CGPoint(x: 0, y: 118)
        star.run(.repeatForever(.sequence([.scale(to: 1.15, duration: 0.8), .scale(to: 1, duration: 0.8)])))
        node.addChild(star)
        node.zPosition = -10
        node.setScale(0.1)
        node.run(.scale(to: 1, duration: 0.5))
    }

    func contains(local p: CGPoint) -> Bool {
        tiers.contains { $0.contains(p) } || hypot(p.x, p.y - 118) < 12
    }

    /// Hang an ornament where clicked (local coords).
    func decorate(at p: CGPoint) {
        guard ornaments < 30 else { return }
        ornaments += 1
        let colors = [rgb(0.9, 0.15, 0.2), rgb(0.98, 0.78, 0.2), rgb(0.25, 0.55, 0.95), rgb(0.85, 0.4, 0.9), rgb(0.95, 0.95, 1)]
        let c = colors.randomElement()!
        let o = ellipse(8, 8, at: p, fill: c)
        o.strokeColor = c.blended(withFraction: 0.4, of: .white) ?? c
        o.lineWidth = 0.8
        o.addChild(ellipse(2.4, 2.4, at: CGPoint(x: -1.5, y: 1.5), fill: NSColor(white: 1, alpha: 0.8)))
        o.setScale(0.1)
        o.run(.scale(to: 1, duration: 0.2))
        let glow = Double.random(in: 0.6...1.4)
        o.run(.repeatForever(.sequence([.fadeAlpha(to: 0.65, duration: glow), .fadeAlpha(to: 1, duration: glow)])))
        node.addChild(o)
    }
}
