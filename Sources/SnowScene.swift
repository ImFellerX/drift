import SpriteKit
import AppKit

/// Clock and pointer sources. The app uses the real ones; the demo renderer swaps in scripted ones.
enum Env {
    static var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    static var mouseLocation: () -> CGPoint = { NSEvent.mouseLocation }
    static var mouseButtonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
}

struct Particle {
    let node: SKSpriteNode
    var p = CGPoint.zero
    var v = CGVector.zero
    var z: CGFloat = 0
    var size: CGFloat = 0
    var phase: CGFloat = 0
    var area: CGFloat = 0
    var on = false
}

struct Surface {
    let kind: SurfKind
    let x0: CGFloat
    let y: CGFloat
    let pile: Pile
    var x1: CGFloat { x0 + pile.width }
}

final class WinState {
    let pile: Pile
    var frame: CGRect
    var lastMove: TimeInterval
    var seen: TimeInterval
    var visible = true
    var history: [(t: TimeInterval, vx: CGFloat)] = []
    init(frame: CGRect, now: TimeInterval) {
        self.frame = frame
        pile = Pile(width: frame.width, maxH: 22, spills: true)
        lastMove = now
        seen = now
    }
}

final class SnowScene: SKScene {
    let screenFrame: CGRect
    var visibleFrame: CGRect
    unowned let tracker: WindowTracker
    let isMain: Bool
    weak var panel: NSPanel?
    private let settings = Settings.shared

    private var lastTime: TimeInterval = 0
    private var now: TimeInterval = 0
    private var t: CGFloat = 0

    private var flakes: [Particle] = []
    private var freeFlakes: [Int] = []
    private var clumps: [Particle] = []
    private var freeClumps: [Int] = []
    private var spawnAcc: CGFloat = 0
    private var wind: CGFloat = 0

    private let pileLayer = SKNode()
    private var winStates: [CGWindowID: WinState] = [:]
    private var lastGen = -1
    private(set) var ground: Pile!
    private var groundY: CGFloat = 0
    private var dockPile: Pile?
    private var dockRect: CGRect?
    private var surfaces: [Surface] = []

    private var mouse = CGPoint.zero
    private var mouseInside = false
    private var mouseVel = CGVector.zero
    private var mouseSamples: [(t: TimeInterval, p: CGPoint)] = []
    private var capturing = false

    private var balls: [Ball] = []
    private var held: Ball?
    private var stacks: [Stack] = []

    private var fox: Fox?
    private var plough: Plough?
    private var ploughCooldown: TimeInterval = 0
    private var sleigh: SKNode?
    private var sleighT: CGFloat = 0
    private var sleighDur: CGFloat = 16
    private var sleighY: CGFloat = 0
    private var sleighDir: CGFloat = 1
    private var nextSanta: TimeInterval = 0
    private var trees: [Tree] = []

    private let maxFlakes = 2200
    private let maxClumps = 500
    private let gravity: CGFloat = 1500

    init(size: CGSize, screenFrame: CGRect, visibleFrame: CGRect, tracker: WindowTracker, isMain: Bool) {
        self.screenFrame = screenFrame
        self.visibleFrame = visibleFrame
        self.tracker = tracker
        self.isMain = isMain
        super.init(size: size)
        backgroundColor = .clear
        anchorPoint = .zero
        pileLayer.zPosition = 0
        addChild(pileLayer)
        ground = Pile(width: size.width, maxH: 26, spills: false)
        pileLayer.addChild(ground.node)

        for _ in 0..<maxFlakes {
            let n = SKSpriteNode(texture: Textures.flake)
            n.isHidden = true
            addChild(n)
            flakes.append(Particle(node: n))
        }
        freeFlakes = Array((0..<maxFlakes).reversed())
        for _ in 0..<maxClumps {
            let n = SKSpriteNode(texture: Textures.clump)
            n.isHidden = true
            n.zPosition = 8
            n.color = rgb(0.93, 0.96, 1)
            n.colorBlendFactor = 1
            addChild(n)
            clumps.append(Particle(node: n))
        }
        freeClumps = Array((0..<maxClumps).reversed())
        nextSanta = Env.now() + Double.random(in: 120...300)
        // Pre-fill the sky so it doesn't start empty.
        for _ in 0..<Int(80 + settings.amount * 500) { spawnFlake(y: CGFloat.random(in: 0...size.height)) }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Geometry helpers

    private var visibleTopLocal: CGFloat { visibleFrame.maxY - screenFrame.minY }

    private func localRect(_ g: CGRect) -> CGRect { g.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY) }

    private func surface(_ k: SurfKind) -> Surface? { surfaces.first { $0.kind == k } }

    /// The bottom walking line (dock top where the dock is, ground elsewhere), including snow.
    func bottomHeight(at x: CGFloat) -> CGFloat {
        if let d = dockRect, let dp = dockPile, x >= d.minX, x <= d.maxX {
            return d.maxY + dp.height(at: x - d.minX)
        }
        return groundY + ground.height(at: x)
    }

    private func bottomSurface(at x: CGFloat) -> SurfKind {
        if let d = dockRect, x >= d.minX, x <= d.maxX { return .dock }
        return .ground
    }

    /// Highest surface top crossed while moving from y0 down to y1 at x.
    private func hitSurface(x: CGFloat, y0: CGFloat, y1: CGFloat, lift: CGFloat = 0) -> (Surface, CGFloat)? {
        var best: (Surface, CGFloat)?
        for s in surfaces where x >= s.x0 && x < s.x1 {
            let lx = x - s.x0
            if s.pile.isCovered(at: lx) { continue }
            let top = s.y + s.pile.height(at: lx) + lift
            if y0 >= top && y1 < top {
                if best == nil || top > best!.1 { best = (s, top) }
            }
        }
        return best
    }

    // MARK: - Spawning

    private func spawnFlake(y: CGFloat? = nil) {
        guard let i = freeFlakes.popLast() else { return }
        var f = flakes[i]
        f.z = pow(CGFloat.random(in: 0...1), 0.85)
        f.size = (1.6 + 4.8 * f.z) * CGFloat(settings.flakeSize)
        f.p = CGPoint(x: CGFloat.random(in: -size.width * 0.15...size.width * 1.15), y: y ?? size.height + 10)
        f.v = .zero
        f.phase = CGFloat.random(in: 0...(2 * .pi))
        f.on = true
        f.node.size = CGSize(width: f.size, height: f.size)
        f.node.alpha = 0.35 + 0.65 * f.z
        f.node.zPosition = f.z > 0.35 ? 9 : -20
        f.node.position = f.p
        f.node.isHidden = false
        flakes[i] = f
    }

    func spawnClump(at p: CGPoint, vel: CGVector, area: CGFloat) {
        guard let i = freeClumps.popLast() else { return }
        var c = clumps[i]
        c.p = p
        c.v = vel
        c.area = area
        c.size = max(3, 2 * sqrt(area / .pi) + 2)
        c.on = true
        c.node.size = CGSize(width: c.size, height: c.size)
        c.node.position = p
        c.node.alpha = 1
        c.node.isHidden = false
        clumps[i] = c
    }

    /// Break a removed chunk of snow into falling clumps.
    private func emit(_ chunks: [(x: CGFloat, y: CGFloat, area: CGFloat)], origin: CGPoint, vel: CGVector, spread: CGFloat) {
        for ch in chunks {
            var a = ch.area
            while a > 0.4 {
                let piece = min(a, CGFloat.random(in: 6...16))
                a -= piece
                spawnClump(at: CGPoint(x: origin.x + ch.x + randf(-3, 3), y: origin.y + ch.y + randf(0, 4)),
                           vel: CGVector(dx: vel.dx + randf(-spread, spread), dy: vel.dy + randf(-spread * 0.3, spread)),
                           area: piece)
            }
        }
    }

    // MARK: - Window sync

    private func syncWindows() {
        guard tracker.generation != lastGen else { return }
        lastGen = tracker.generation
        let wins = tracker.windows
        let tnow = tracker.time
        var seen = Set<CGWindowID>()

        for (idx, w) in wins.enumerated() {
            let topMid = CGPoint(x: w.frame.midX, y: w.frame.maxY - 1)
            guard screenFrame.contains(topMid) else { continue }
            seen.insert(w.id)
            let st: WinState
            if let s = winStates[w.id] {
                st = s
                if !st.visible { st.visible = true; st.pile.node.isHidden = false; st.frame = w.frame }
            } else {
                st = WinState(frame: w.frame, now: tnow)
                winStates[w.id] = st
                pileLayer.addChild(st.pile.node)
            }
            let old = st.frame
            if abs(old.width - w.frame.width) > 0.5 { st.pile.resize(to: w.frame.width) }
            let dx = w.frame.minX - old.minX, dy = w.frame.maxY - old.maxY
            if abs(dx) + abs(dy) > 0.5 {
                let dt = max(1.0 / 120, tnow - st.lastMove)
                windowMoved(st, id: w.id, v: CGVector(dx: dx / CGFloat(min(dt, 0.25)), dy: dy / CGFloat(min(dt, 0.25))), now: tnow)
                st.lastMove = tnow
            } else if tnow - st.lastMove > 0.25 {
                st.history.removeAll()
                st.lastMove = tnow
            }
            st.frame = w.frame
            st.seen = tnow
            let lr = localRect(w.frame)
            st.pile.node.position = CGPoint(x: lr.minX, y: lr.maxY)

            // Occlusion: snow is hidden where a window in front covers the top edge.
            // Front windows reaching into the pile's area clip it at their bottom edge.
            let strip = CGRect(x: w.frame.minX, y: w.frame.maxY, width: w.frame.width, height: st.pile.maxH + 6)
            let fronts = wins[..<idx].filter { $0.frame.intersects(strip) }.map { $0.frame }
            let pile = st.pile
            let top = w.frame.maxY
            var changed = false
            for i in 0..<pile.count {
                let x = w.frame.minX + (CGFloat(i) + 0.5) * Pile.binW
                var c = false
                var lim = CGFloat.infinity
                for f in fronts where x >= f.minX && x <= f.maxX {
                    if f.minY <= top + 2 { c = true; break }
                    lim = min(lim, f.minY - top - 1)
                }
                if pile.covered[i] != c { pile.covered[i] = c; changed = true }
                if pile.limit[i] != lim { pile.limit[i] = lim; changed = true }
            }
            if changed { pile.dirty = true }
        }

        for (id, st) in winStates where !seen.contains(id) {
            if st.visible {
                st.visible = false
                st.pile.node.isHidden = true
                dislodgeStacks(on: .window(id), vel: .zero)
            }
            if tnow - st.seen > 1200 {
                st.pile.node.removeFromParent()
                winStates[id] = nil
            }
        }

        // Dock
        if let df = tracker.dockFrame, screenFrame.intersects(df) {
            let lr = localRect(df)
            dockRect = lr
            if dockPile == nil {
                let p = Pile(width: lr.width, maxH: 18, spills: true)
                dockPile = p
                pileLayer.addChild(p.node)
            }
            dockPile!.resize(to: lr.width)
            dockPile!.node.position = CGPoint(x: lr.minX, y: lr.maxY)
            groundY = 0
        } else {
            if dockPile != nil { dockPile!.node.removeFromParent(); dockPile = nil; dislodgeStacks(on: .dock, vel: .zero) }
            dockRect = nil
            // Without Accessibility we can't see the Dock; rest on top of the reserved Dock area instead.
            groundY = max(0, visibleFrame.minY - screenFrame.minY)
        }
        ground.node.position = CGPoint(x: 0, y: groundY)
        if let d = dockRect {
            for i in 0..<ground.count {
                let x = (CGFloat(i) + 0.5) * Pile.binW
                let c = x > d.minX && x < d.maxX
                if ground.covered[i] != c { ground.covered[i] = c; ground.dirty = true }
            }
        } else if ground.covered.contains(true) {
            for i in 0..<ground.count { ground.covered[i] = false }
            ground.dirty = true
        }
    }

    private func windowMoved(_ st: WinState, id: CGWindowID, v: CGVector, now tnow: TimeInterval) {
        dislodgeStacks(on: .window(id), vel: CGVector(dx: v.dx * 0.4, dy: max(0, v.dy * 0.3) + 120))
        st.history.append((tnow, v.dx))
        st.history.removeAll { tnow - $0.t > 0.8 }
        var flips = 0
        var last: CGFloat = 0
        for e in st.history where abs(e.vx) > 220 {
            if last != 0 && (e.vx > 0) != (last > 0) { flips += 1 }
            last = e.vx
        }
        let lr = localRect(st.frame)
        let origin = CGPoint(x: lr.minX, y: lr.maxY)
        if flips >= 3 {
            // Shaken: everything flies off.
            emit(st.pile.removeFraction(1), origin: origin, vel: CGVector(dx: v.dx * 0.3, dy: 260), spread: 320)
            st.history.removeAll()
            return
        }
        let speed = hypot(v.dx, v.dy)
        if speed > 70 {
            let f = min(0.55, 0.05 + speed / 2800)
            emit(st.pile.removeFraction(f), origin: origin, vel: CGVector(dx: v.dx * 0.35, dy: max(-200, v.dy * 0.3) + 40), spread: 70)
        }
    }

    private func rebuildSurfaces() {
        surfaces.removeAll(keepingCapacity: true)
        guard settings.accumulate else { return }
        for (id, st) in winStates where st.visible {
            let lr = localRect(st.frame)
            surfaces.append(Surface(kind: .window(id), x0: lr.minX, y: lr.maxY, pile: st.pile))
        }
        if let d = dockRect, let dp = dockPile {
            surfaces.append(Surface(kind: .dock, x0: d.minX, y: d.maxY, pile: dp))
        }
        surfaces.append(Surface(kind: .ground, x0: 0, y: groundY, pile: ground))
    }

    // MARK: - Frame update

    override func update(_ currentTime: TimeInterval) {
        let dtRaw = lastTime == 0 ? 1.0 / 60 : currentTime - lastTime
        lastTime = currentTime
        let dt = CGFloat(min(max(dtRaw, 0.001), 1.0 / 20))
        now = Env.now()
        t += dt

        syncWindows()
        rebuildSurfaces()
        updateMouse(dt)

        let W = CGFloat(settings.wind)
        let target = W * (60 * sin(t * 0.045 + 1) + 40 * sin(t * 0.31) * sin(t * 0.17) + 25)
        wind += (target - wind) * min(1, dt * 0.8)

        // Spawn
        let rate = (15 + pow(CGFloat(settings.amount), 1.4) * 520) * (size.width / 1440)
        spawnAcc += rate * dt
        while spawnAcc >= 1 { spawnAcc -= 1; spawnFlake() }

        updateFlakes(dt)
        updateClumps(dt)
        updatePiles()
        updateBalls(dt)
        updateStacks()
        if isMain { updateFox(dt); updatePlough(dt); updateSanta(dt) }
        updateTrees()
        updateCapture()
    }

    private func updateMouse(_ dt: CGFloat) {
        let g = Env.mouseLocation()
        let p = CGPoint(x: g.x - screenFrame.minX, y: g.y - screenFrame.minY)
        mouseInside = screenFrame.contains(g)
        let inst = CGVector(dx: (p.x - mouse.x) / dt, dy: (p.y - mouse.y) / dt)
        let k = min(1, dt * 12)
        mouseVel = CGVector(dx: mouseVel.dx + (inst.dx - mouseVel.dx) * k, dy: mouseVel.dy + (inst.dy - mouseVel.dy) * k)
        mouse = p
        mouseSamples.append((now, p))
        mouseSamples.removeAll { now - $0.t > 0.1 }
    }

    private func updateFlakes(_ dt: CGFloat) {
        let decay = exp(-1.6 * dt)
        let fs = CGFloat(settings.flakeSize)
        let accumulate = settings.accumulate
        let mouseActive = mouseInside && hypot(mouseVel.dx, mouseVel.dy) > 30
        let mr: CGFloat = 120
        for i in 0..<flakes.count where flakes[i].on {
            var f = flakes[i]
            let sway = sin(t * (0.7 + f.z * 0.9) + f.phase) * (6 + 20 * f.z)
            if mouseActive && f.z > 0.3 {
                let dx = f.p.x - mouse.x, dy = f.p.y - mouse.y
                let d2 = dx * dx + dy * dy
                if d2 < mr * mr {
                    let fall = 1 - sqrt(d2) / mr
                    f.v.dx += mouseVel.dx * fall * 0.06
                    f.v.dy += mouseVel.dy * fall * 0.06
                }
            }
            f.v.dx *= decay
            f.v.dy *= decay
            let fallSpeed = (26 + 78 * f.z) * (0.75 + 0.25 * fs)
            let prevY = f.p.y
            f.p.x += (wind * (0.3 + 0.7 * f.z) + sway + f.v.dx) * dt
            f.p.y += (-fallSpeed + f.v.dy) * dt
            if accumulate && f.z > 0.35, let (s, _) = hitSurface(x: f.p.x, y0: prevY, y1: f.p.y) {
                s.pile.add(at: f.p.x - s.x0, area: f.size * f.size * 0.055)
                f.on = false
            } else if f.p.y < -12 || f.p.x < -size.width * 0.2 || f.p.x > size.width * 1.2 {
                f.on = false
            }
            if f.on {
                f.node.position = f.p
            } else {
                f.node.isHidden = true
                freeFlakes.append(i)
            }
            flakes[i] = f
        }
    }

    private func updateClumps(_ dt: CGFloat) {
        let drag = exp(-0.5 * dt)
        for i in 0..<clumps.count where clumps[i].on {
            var c = clumps[i]
            c.v.dy -= 900 * dt
            c.v.dx *= drag
            let prevY = c.p.y
            c.p.x += c.v.dx * dt
            c.p.y += c.v.dy * dt
            if c.v.dy < 0, let (s, _) = hitSurface(x: c.p.x, y0: prevY, y1: c.p.y) {
                s.pile.add(at: c.p.x - s.x0, area: c.area)
                c.on = false
            } else if c.p.y < -20 || c.p.x < -60 || c.p.x > size.width + 60 {
                c.on = false
            }
            if c.on {
                c.node.position = c.p
            } else {
                c.node.isHidden = true
                freeClumps.append(i)
            }
            clumps[i] = c
        }
    }

    private func updatePiles() {
        for s in surfaces {
            s.pile.relax()
            if s.pile.spillL > 10 || s.pile.spillR > 10 {
                if s.pile.spillL > 10 {
                    spawnClump(at: CGPoint(x: s.x0 - 1, y: s.y + 2), vel: CGVector(dx: randf(-40, -10), dy: randf(0, 20)), area: s.pile.spillL)
                    s.pile.spillL = 0
                }
                if s.pile.spillR > 10 {
                    spawnClump(at: CGPoint(x: s.x1 + 1, y: s.y + 2), vel: CGVector(dx: randf(10, 40), dy: randf(0, 20)), area: s.pile.spillR)
                    s.pile.spillR = 0
                }
            }
            s.pile.rebuild()
        }
    }

    // MARK: - Snowballs & snowmen

    private func updateBalls(_ dt: CGFloat) {
        if let b = held {
            if !Env.mouseButtonDown() {
                // Release: fling with recent pointer velocity.
                var v = CGVector.zero
                if let a = mouseSamples.first, let z = mouseSamples.last, z.t - a.t > 0.01 {
                    v = CGVector(dx: (z.p.x - a.p.x) / CGFloat(z.t - a.t), dy: (z.p.y - a.p.y) / CGFloat(z.t - a.t))
                }
                let sp = hypot(v.dx, v.dy)
                if sp > 2400 { v = CGVector(dx: v.dx / sp * 2400, dy: v.dy / sp * 2400) }
                b.vel = v
                b.state = .flying
                b.node.zPosition = 5
                held = nil
            } else {
                b.pos = mouse
                b.node.position = mouse
            }
        }
        for b in balls where b.state == .flying {
            b.vel.dy -= gravity * dt
            let prev = b.pos
            b.pos.x += b.vel.dx * dt
            b.pos.y += b.vel.dy * dt
            b.node.zRotation -= b.vel.dx * dt / max(b.r, 1) * 0.5
            if b.pos.x < b.r { b.pos.x = b.r; b.vel.dx = abs(b.vel.dx) * 0.5 }
            if b.pos.x > size.width - b.r { b.pos.x = size.width - b.r; b.vel.dx = -abs(b.vel.dx) * 0.5 }
            if b.pos.y > size.height - b.r { b.pos.y = size.height - b.r; b.vel.dy = -abs(b.vel.dy) * 0.4 }
            if b.vel.dy < 0 { landBall(b, prev: prev) }
            if b.pos.y < -60 { removeBall(b) }
            b.node.position = b.pos
        }
    }

    private func landBall(_ b: Ball, prev: CGPoint) {
        var bestY: CGFloat = -.infinity
        var bestStack: Stack?
        var bestSurf: Surface?
        if let (s, top) = hitSurface(x: b.pos.x, y0: prev.y - b.r * 0.9, y1: b.pos.y - b.r * 0.9) {
            bestY = top + b.r * 0.9
            bestSurf = s
        }
        for st in stacks where st.balls.count < 3 && !st.isSnowman {
            guard let top = st.balls.last, top !== b else { continue }
            let cy = top.pos.y + top.r * 0.78 + b.r * 0.78
            if abs(b.pos.x - top.pos.x) < top.r * 0.95 && prev.y >= cy && b.pos.y < cy && cy > bestY {
                bestY = cy
                bestStack = st
                bestSurf = nil
            }
        }
        guard bestStack != nil || bestSurf != nil else { return }
        let speed = hypot(b.vel.dx, b.vel.dy)
        if speed > 1350 {
            splat(b, at: CGPoint(x: b.pos.x, y: bestY - b.r * 0.6))
            return
        }
        b.vel = .zero
        b.state = .resting
        b.pos.y = bestY
        b.node.zRotation = 0
        if let st = bestStack {
            b.pos.x = st.balls.last!.pos.x
            st.balls.append(b)
            st.builtAt = now
            if st.balls.count == 3 { st.becomeSnowman() }
        } else if let s = bestSurf {
            stacks.append(Stack(ball: b, surface: s.kind, relX: b.pos.x - s.x0, now: now))
        }
    }

    private func splat(_ b: Ball, at p: CGPoint) {
        let area = CGFloat.pi * b.r * b.r * 0.8
        let n = min(28, Int(area / 10) + 4)
        for _ in 0..<n {
            let a = randf(0.15, .pi - 0.15)
            let s = randf(120, 420)
            spawnClump(at: p, vel: CGVector(dx: cos(a) * s + b.vel.dx * 0.15, dy: sin(a) * s), area: area / CGFloat(n))
        }
        removeBall(b)
    }

    private func removeBall(_ b: Ball) {
        b.node.removeFromParent()
        balls.removeAll { $0 === b }
        if held === b { held = nil }
    }

    func addBall(r: CGFloat, at p: CGPoint, vel: CGVector = .zero) -> Ball {
        let b = Ball(r: r, pos: p)
        b.vel = vel
        addChild(b.node)
        balls.append(b)
        return b
    }

    private func dislodgeStacks(on k: SurfKind, vel: CGVector) {
        for st in stacks where st.surface == k { knockOver(st, vel: vel) }
    }

    private func knockOver(_ st: Stack, vel: CGVector) {
        st.stripDecorations()
        for (i, b) in st.balls.enumerated() {
            b.state = .flying
            b.vel = CGVector(dx: vel.dx + randf(-60, 60) + CGFloat(i) * vel.dx * 0.2, dy: vel.dy + randf(40, 140))
        }
        stacks.removeAll { $0 === st }
    }

    /// Fox pounce / plough: the snowman bursts into snow.
    func smash(_ st: Stack) {
        st.stripDecorations()
        stacks.removeAll { $0 === st }
        for b in st.balls {
            b.vel = CGVector(dx: randf(-80, 80), dy: 0)
            splat(b, at: b.pos)
        }
    }

    private func updateStacks() {
        for st in stacks {
            guard let s = surface(st.surface), st.relX >= 0, st.relX < s.pile.width, !s.pile.isCovered(at: st.relX) else {
                knockOver(st, vel: .zero)
                continue
            }
            let headroom = s.pile.limit[s.pile.index(st.relX)]
            let stackH = st.balls.reduce(CGFloat(0)) { $0 + $1.r * 1.7 }
            if headroom < s.pile.height(at: st.relX) + stackH {
                knockOver(st, vel: .zero)
                continue
            }
            let x = s.x0 + st.relX
            var y = s.y + s.pile.height(at: st.relX)
            for (i, b) in st.balls.enumerated() {
                y += i == 0 ? b.r * 0.9 : st.balls[i - 1].r * 0.78 + b.r * 0.78
                b.pos = CGPoint(x: x, y: y)
                b.node.position = b.pos
            }
        }
    }

    // MARK: - Fox

    private func updateFox(_ dt: CGFloat) {
        if !settings.fox {
            fox?.node.removeFromParent(); fox = nil
            return
        }
        if fox == nil {
            let f = Fox(x: size.width * randf(0.15, 0.85))
            fox = f
            addChild(f.node)
            f.node.alpha = 0
            f.node.run(.fadeIn(withDuration: 0.6))
        }
        guard let f = fox else { return }
        f.timer -= dt
        var moving = false
        func pickNext() {
            let r = CGFloat.random(in: 0...1)
            if r < 0.45 { f.set(.sit); f.timer = randf(4, 9) }
            else if r < 0.65 { f.set(.nap); f.timer = randf(18, 40) }
            else { f.set(.walk); f.targetX = randf(40, size.width - 40) }
        }
        switch f.mode {
        case .walk, .hunt:
            if f.mode == .hunt, let st = f.huntTarget, let base = st.balls.first {
                f.targetX = base.pos.x - 40 * (base.pos.x > f.x ? 1 : -1)
            } else if f.mode == .hunt {
                f.set(.walk)
            }
            let dx = f.targetX - f.x
            let speed: CGFloat = f.mode == .hunt ? 170 : 62
            if abs(dx) < 3 {
                if f.mode == .hunt, let st = f.huntTarget, let base = st.balls.first {
                    f.dir = base.pos.x > f.x ? 1 : -1
                    f.leapFrom = CGPoint(x: f.x, y: f.y)
                    f.leapT = 0
                    f.set(.leap)
                } else { pickNext() }
            } else {
                f.dir = dx > 0 ? 1 : -1
                f.x += max(-speed * dt, min(speed * dt, dx))
                moving = true
            }
        case .leap:
            f.leapT += dt / 0.5
            if let st = f.huntTarget, let base = st.balls.first {
                let to = CGPoint(x: base.pos.x, y: base.pos.y)
                let k = min(1, f.leapT)
                f.x = f.leapFrom.x + (to.x - f.leapFrom.x) * k
                f.y = f.leapFrom.y + (to.y - f.leapFrom.y) * k + sin(k * .pi) * 60
                if k >= 1 {
                    smash(st)
                    f.huntTarget = nil
                    f.set(.happy)
                    f.timer = 3
                    hearts(at: CGPoint(x: f.x, y: f.y + 40), count: 3)
                }
            } else {
                f.set(.walk); f.targetX = f.x
            }
        case .sit, .happy:
            if f.mode == .sit, mouseInside, abs(mouse.x - f.x) < 500 { f.dir = mouse.x > f.x ? 1 : -1 }
            if f.timer <= 0 { f.set(.walk); f.targetX = randf(40, size.width - 40) }
        case .nap:
            f.effectTimer -= dt
            if f.effectTimer <= 0 {
                f.effectTimer = 1.3
                let z = SKLabelNode(text: "z")
                z.fontName = "Avenir-Heavy"
                z.fontSize = 11
                z.fontColor = rgb(0.85, 0.9, 1)
                z.position = CGPoint(x: f.x + 12 * f.dir, y: f.y + 22)
                z.zPosition = 10
                addChild(z)
                z.run(.sequence([.group([.moveBy(x: 14 * f.dir, y: 26, duration: 2), .scale(to: 1.6, duration: 2), .fadeOut(withDuration: 2)]), .removeFromParent()]))
            }
            if f.timer <= 0 { f.set(.walk); f.targetX = randf(40, size.width - 40) }
        }
        // Look for an abandoned snowman to pounce on.
        if f.mode != .hunt && f.mode != .leap && f.mode != .nap {
            if let st = stacks.first(where: { $0.isSnowman && $0.surface.isBottom && now - $0.builtAt > 75 }) {
                f.huntTarget = st
                f.set(.hunt)
            }
        }
        if f.mode != .leap {
            let gy = bottomHeight(at: f.x)
            f.y += (gy - f.y) * min(1, dt * 14)
        }
        f.node.position = CGPoint(x: f.x, y: f.y)
        f.animate(dt: dt, t: t, moving: moving, lookAt: mouseInside ? mouse : nil)
    }

    private func hearts(at p: CGPoint, count: Int) {
        for i in 0..<count {
            let h = SKLabelNode(text: "♥")
            h.fontName = "Helvetica-Bold"
            h.fontSize = randf(12, 18)
            h.fontColor = rgb(1, 0.35, 0.5)
            h.position = CGPoint(x: p.x + randf(-10, 10), y: p.y)
            h.zPosition = 12
            h.alpha = 0
            addChild(h)
            h.run(.sequence([.wait(forDuration: Double(i) * 0.18),
                             .group([.fadeIn(withDuration: 0.15), .moveBy(x: randf(-14, 14), y: 46, duration: 1.4),
                                     .sequence([.wait(forDuration: 0.8), .fadeOut(withDuration: 0.6)])]),
                             .removeFromParent()]))
        }
    }

    var foxPosition: CGPoint? { fox?.node.position }

    func petFox() {
        guard let f = fox else { return }
        f.set(.happy)
        f.timer = 3.5
        f.huntTarget = nil
        hearts(at: CGPoint(x: f.x, y: f.y + 36), count: 4)
    }

    // MARK: - Snowplough

    func callPlough() {
        guard plough == nil else { return }
        let dockFull = (dockPile?.meanHeight ?? 0) > ground.meanHeight
        let kind: SurfKind = dockFull && dockPile != nil ? .dock : .ground
        guard let s = surface(kind) ?? surface(.ground) else { return }
        let p = Plough(surface: s.kind, startX: -45)
        plough = p
        addChild(p.node)
    }

    private func updatePlough(_ dt: CGFloat) {
        if plough == nil, settings.autoPlough, now > ploughCooldown {
            let full = max(ground.meanHeight / ground.maxH, (dockPile.map { $0.meanHeight / $0.maxH }) ?? 0)
            if full > 0.55 { callPlough(); ploughCooldown = now + 20 }
        }
        guard let p = plough else { return }
        guard let s = surface(p.surface) else { p.node.removeFromParent(); plough = nil; return }
        let speed: CGFloat = 110
        p.x += speed * dt
        p.animate(dt: dt, speed: speed)
        // Blade pushes snow forward; some sprays up.
        let taken = s.pile.clear(from: p.x + 14, to: p.x + 28, keep: 0.04)
        p.carried += taken
        if p.carried > 0 {
            let push = p.carried * 0.5
            s.pile.add(at: p.x + 34, area: push * 0.3)
            p.carried -= push * 0.3
            if Int.random(in: 0..<3) == 0, p.carried > 8 {
                let a = min(p.carried * 0.2, 14)
                p.carried -= a
                spawnClump(at: CGPoint(x: s.x0 + p.x + 30, y: s.y + 16), vel: CGVector(dx: randf(60, 200), dy: randf(80, 260)), area: a)
            }
        }
        for st in stacks where st.surface == p.surface && abs(st.relX - (p.x + 30)) < 10 {
            if st.isSnowman { smash(st) } else { knockOver(st, vel: CGVector(dx: 260, dy: 220)) }
        }
        var y = s.y
        if p.surface == .dock, let d = dockRect {
            // climb up from the ground onto the Dock shelf
            let k = min(1, max(0, (p.x + 45) / 40))
            y = groundY + (d.maxY - groundY) * k
        }
        p.node.position = CGPoint(x: s.x0 + p.x, y: y)
        if p.x > s.pile.width + 40 {
            p.node.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
            plough = nil
        }
    }

    // MARK: - Santa

    private var isHolidaySeason: Bool {
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        return (c.month == 12) || (c.month == 1 && (c.day ?? 99) <= 6) || (c.month == 11 && (c.day ?? 0) >= 25)
    }

    func sendSanta() {
        guard sleigh == nil else { return }
        let s = makeSleigh()
        sleighDir = Bool.random() ? 1 : -1
        s.xScale = sleighDir
        sleighY = size.height * randf(0.62, 0.82)
        sleighT = 0
        sleighDur = 15
        s.zPosition = -15
        s.setScale(0.9)
        s.xScale = 0.9 * sleighDir
        addChild(s)
        sleigh = s
    }

    private func updateSanta(_ dt: CGFloat) {
        if sleigh == nil, settings.santa, isHolidaySeason, now > nextSanta {
            sendSanta()
            nextSanta = now + Double.random(in: 600...1200)
        }
        guard let s = sleigh else { return }
        sleighT += dt
        let k = sleighT / sleighDur
        let span = size.width + 600
        let x = sleighDir > 0 ? -300 + span * k : size.width + 300 - span * k
        let y = sleighY + sin(k * .pi * 3) * 30 + k * 40
        s.position = CGPoint(x: x, y: y)
        // sparkle trail
        if Int(t * 60) % 2 == 0 {
            let sp = SKSpriteNode(texture: Textures.sparkle)
            sp.size = CGSize(width: randf(3, 7), height: randf(3, 7))
            sp.color = rgb(1, 0.92, 0.6)
            sp.colorBlendFactor = 1
            sp.position = CGPoint(x: x - sleighDir * randf(0, 10), y: y + randf(-4, 10))
            sp.zPosition = -16
            addChild(sp)
            sp.run(.sequence([.group([.moveBy(x: 0, y: -24, duration: 1.4), .fadeOut(withDuration: 1.4)]), .removeFromParent()]))
        }
        if k >= 1 { s.removeFromParent(); sleigh = nil }
    }

    // MARK: - Trees

    func plantTree() {
        guard trees.count < 3 else { return }
        var x: CGFloat = 0
        for _ in 0..<40 {
            x = randf(70, size.width - 70)
            let inDock = dockRect.map { x > $0.minX - 60 && x < $0.maxX + 60 } ?? false
            if !inDock && !trees.contains(where: { abs($0.relX - x) < 120 }) { break }
        }
        let tr = Tree(relX: x)
        trees.append(tr)
        addChild(tr.node)
    }

    func removeTrees() {
        for tr in trees { tr.node.run(.sequence([.scale(to: 0.01, duration: 0.3), .removeFromParent()])) }
        trees.removeAll()
    }

    private func updateTrees() {
        for tr in trees {
            tr.node.position = CGPoint(x: tr.relX, y: groundY)
        }
    }

    // MARK: - Menu actions

    func buildSnowman() {
        var x: CGFloat = 0
        for _ in 0..<30 {
            x = randf(80, size.width - 80)
            let inDock = dockRect.map { x > $0.minX - 40 && x < $0.maxX + 40 } ?? false
            if !inDock && !stacks.contains(where: { abs($0.balls[0].pos.x - x) < 80 }) && !trees.contains(where: { abs($0.relX - x) < 70 }) { break }
        }
        let base = bottomHeight(at: x)
        let radii: [CGFloat] = [21, 16, 11.5]
        for (i, r) in radii.enumerated() {
            run(.sequence([.wait(forDuration: Double(i) * 0.55), .run { [weak self] in
                guard let self else { return }
                let b = self.addBall(r: r, at: CGPoint(x: x, y: base + 230), vel: .zero)
                b.node.alpha = 0
                b.node.run(.fadeIn(withDuration: 0.15))
            }]))
        }
    }

    func shakeAll() {
        for (_, st) in winStates where st.visible {
            let lr = localRect(st.frame)
            emit(st.pile.removeFraction(1), origin: CGPoint(x: lr.minX, y: lr.maxY), vel: CGVector(dx: 0, dy: 180), spread: 260)
        }
        if let d = dockRect, let dp = dockPile {
            emit(dp.removeFraction(1), origin: CGPoint(x: d.minX, y: d.maxY), vel: CGVector(dx: 0, dy: 150), spread: 200)
        }
        _ = ground.removeFraction(1)
        for st in stacks { smash(st) }
    }

    // MARK: - Mouse interaction

    private func hitPile(_ p: CGPoint) -> (Surface, CGFloat)? {
        for s in surfaces where p.x >= s.x0 && p.x < s.x1 {
            let lx = p.x - s.x0
            let h = s.pile.height(at: lx)
            if h >= 5 && p.y >= s.y - 3 && p.y <= s.y + h + 4 { return (s, lx) }
        }
        return nil
    }

    private func hitStack(_ p: CGPoint) -> Stack? {
        stacks.first { st in st.balls.contains { hypot($0.pos.x - p.x, $0.pos.y - p.y) < $0.r + 3 } }
    }

    private func hitTree(_ p: CGPoint) -> Tree? {
        trees.first { $0.contains(local: CGPoint(x: p.x - $0.node.position.x, y: p.y - $0.node.position.y)) }
    }

    private func hitLooseBall(_ p: CGPoint) -> Ball? {
        balls.first { $0.state != .resting && hypot($0.pos.x - p.x, $0.pos.y - p.y) < $0.r + 4 }
    }

    private func wantsCapture(_ p: CGPoint) -> Bool {
        if held != nil { return true }
        guard mouseInside, p.y < visibleTopLocal else { return false }
        if hitStack(p) != nil || hitLooseBall(p) != nil { return true }
        if let f = fox, f.contains(p) { return true }
        if hitTree(p) != nil { return true }
        return hitPile(p) != nil
    }

    private func updateCapture() {
        let want = wantsCapture(mouse)
        if want != capturing {
            capturing = want
            panel?.ignoresMouseEvents = !want
        }
    }

    override func mouseDown(with event: NSEvent) {
        pointerDown(at: event.location(in: self))
    }

    /// A click at p (scene coordinates): pick up a snowball, pet the fox, decorate a tree or scoop snow.
    func pointerDown(at p: CGPoint) {
        if let st = hitStack(p), let top = st.balls.last {
            st.stripDecorations()
            st.balls.removeLast()
            if st.balls.isEmpty { stacks.removeAll { $0 === st } } else { st.builtAt = now }
            grab(top)
            return
        }
        if let b = hitLooseBall(p) { grab(b); return }
        if let f = fox, f.contains(p) { petFox(); return }
        if let tr = hitTree(p) {
            tr.decorate(at: CGPoint(x: p.x - tr.node.position.x, y: p.y - tr.node.position.y))
            return
        }
        if let (s, lx) = hitPile(p) {
            let area = s.pile.take(around: lx, radius: 20)
            let r = min(22, max(9, sqrt(area / .pi) * 1.15))
            let b = addBall(r: r, at: p)
            b.node.setScale(0.3)
            b.node.run(.scale(to: 1, duration: 0.12))
            grab(b)
            for _ in 0..<5 {
                spawnClump(at: CGPoint(x: p.x + randf(-8, 8), y: s.y + s.pile.height(at: lx) + 2), vel: CGVector(dx: randf(-80, 80), dy: randf(60, 180)), area: 1.5)
            }
        }
    }

    private func grab(_ b: Ball) {
        b.state = .held
        b.vel = .zero
        b.node.zPosition = 20
        held = b
        capturing = true
        panel?.ignoresMouseEvents = false
    }
}
