import AppKit
import ApplicationServices

struct TrackedWindow {
    let id: CGWindowID
    /// Cocoa global coordinates (origin bottom-left of the primary screen).
    let frame: CGRect
}

/// Polls the on-screen window list (front to back) and the Dock's icon shelf.
final class WindowTracker {
    private(set) var windows: [TrackedWindow] = []
    private(set) var dockFrame: CGRect?
    private(set) var generation = 0
    private(set) var time: TimeInterval = 0
    private var lastDockPoll: TimeInterval = 0
    private let myPID = getpid()

    func poll() {
        let now = Env.now()
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        var out: [TrackedWindow] = []
        out.reserveCapacity(list.count)
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0 else { continue }
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != myPID else { continue }
            if let a = w[kCGWindowAlpha as String] as? Double, a < 0.1 { continue }
            guard let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd) else { continue }
            if r.width < 120 || r.height < 60 { continue }
            guard let num = w[kCGWindowNumber as String] as? UInt32 else { continue }
            out.append(TrackedWindow(id: num, frame: CGRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height)))
        }
        windows = out
        time = now
        generation &+= 1
        if now - lastDockPoll > 1.5 {
            lastDockPoll = now
            dockFrame = Self.readDockFrame(primaryH: primaryH)
        }
    }

    /// Supply window and Dock frames directly instead of polling the system (used by the demo renderer).
    func set(windows: [TrackedWindow], dockFrame: CGRect?, time: TimeInterval) {
        self.windows = windows
        self.dockFrame = dockFrame
        self.time = time
        generation &+= 1
    }

    /// The Dock's icon list frame via Accessibility. nil if not trusted, hidden, or not at the bottom.
    private static func readDockFrame(primaryH: CGFloat) -> CGRect? {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children) == .success,
              let kids = children as? [AXUIElement] else { return nil }
        for child in kids {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &role)
            guard (role as? String) == (kAXListRole as String) else { continue }
            var posRef: CFTypeRef?, sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success else { continue }
            var pos = CGPoint.zero, size = CGSize.zero
            AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
            AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
            guard size.width > size.height else { return nil } // side dock: ignore
            let r = CGRect(x: pos.x, y: primaryH - pos.y - size.height, width: size.width, height: size.height)
            // Must actually be on a screen (autohidden docks sit off-screen).
            guard NSScreen.screens.contains(where: { $0.frame.insetBy(dx: 0, dy: -2).contains(CGPoint(x: r.midX, y: r.maxY - 2)) }) else { return nil }
            return r
        }
        return nil
    }
}
