import AppKit
import SpriteKit
import ServiceManagement

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class ClickView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// One transparent, click-through snow layer per display.
final class Overlay {
    let screen: NSScreen
    let panel: OverlayPanel
    let view: ClickView
    let scene: SnowScene

    init(screen: NSScreen, tracker: WindowTracker, isMain: Bool) {
        self.screen = screen
        panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.setFrame(screen.frame, display: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none

        view = ClickView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        scene = SnowScene(size: screen.frame.size, screenFrame: screen.frame, visibleFrame: screen.visibleFrame, tracker: tracker, isMain: isMain)
        scene.scaleMode = .resizeFill
        scene.panel = panel
        view.presentScene(scene)
        panel.contentView = view
        panel.orderFrontRegardless()
    }

    func close() {
        view.presentScene(nil)
        panel.orderOut(nil)
        panel.close()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var overlays: [Overlay] = []
    private let tracker = WindowTracker()
    private var pollTimer: Timer?
    private let settings = Settings.shared
    private var asleep = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Drift")
            b.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        tracker.poll()
        rebuildOverlays()

        pollTimer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self, !self.asleep, self.settings.enabled else { return }
            self.tracker.poll()
        }
        RunLoop.main.add(pollTimer!, forMode: .common)

        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildOverlays()
        }
        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.setAsleep(true) }
        wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.setAsleep(false) }
        wnc.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.setAsleep(true) }
        wnc.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.setAsleep(false) }
        nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            let fps = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
            self?.overlays.forEach { $0.view.preferredFramesPerSecond = fps }
        }
    }

    private func setAsleep(_ s: Bool) {
        asleep = s
        applyEnabled()
    }

    private func rebuildOverlays() {
        overlays.forEach { $0.close() }
        overlays = NSScreen.screens.enumerated().map { i, s in Overlay(screen: s, tracker: tracker, isMain: i == 0) }
        applyEnabled()
    }

    private func applyEnabled() {
        let on = settings.enabled && !asleep
        for o in overlays {
            o.view.isPaused = !on
            if settings.enabled { o.panel.orderFrontRegardless() } else { o.panel.orderOut(nil) }
        }
    }

    /// The scene on the display under the pointer (falls back to the main display).
    private var activeScene: SnowScene? {
        let m = NSEvent.mouseLocation
        return (overlays.first { $0.screen.frame.contains(m) } ?? overlays.first)?.scene
    }

    private var mainScene: SnowScene? { overlays.first?.scene }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: "Drift — Let it snow", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(item(settings.enabled ? "Pause Snow" : "Resume Snow", #selector(toggleEnabled), key: "s"))
        menu.addItem(.separator())
        menu.addItem(sliderItem("Snowfall", value: settings.amount, min: 0, max: 1, tag: 0))
        menu.addItem(sliderItem("Wind", value: settings.wind, min: 0, max: 1, tag: 1))
        menu.addItem(sliderItem("Flake size", value: settings.flakeSize, min: 0.5, max: 2, tag: 2))
        menu.addItem(.separator())
        menu.addItem(item("Send Out a Snowman", #selector(snowman), key: "n"))
        menu.addItem(item("Plant a Christmas Tree", #selector(plantTree), key: "t"))
        menu.addItem(item("Remove Trees", #selector(removeTrees)))
        menu.addItem(item("Call the Snowplough", #selector(plough)))
        menu.addItem(item("Send Santa", #selector(santa)))
        menu.addItem(item("Shake All Snow Off", #selector(shake), key: "k"))
        menu.addItem(.separator())
        menu.addItem(toggle("Snow Settles on Windows", settings.accumulate, #selector(toggleAccumulate)))
        menu.addItem(toggle("Fox", settings.fox, #selector(toggleFox)))
        menu.addItem(toggle("Santa Visits (Holidays)", settings.santa, #selector(toggleSanta)))
        menu.addItem(toggle("Auto Snowplough", settings.autoPlough, #selector(togglePlough)))

        let wpItem = NSMenuItem(title: "Wallpapers", action: nil, keyEquivalent: "")
        let wp = NSMenu()
        for w in Wallpapers.all {
            let i = item(w.name, #selector(setWallpaper(_:)))
            i.representedObject = w.id
            i.state = settings.wallpaper == w.id ? .on : .off
            wp.addItem(i)
        }
        wp.addItem(.separator())
        wp.addItem(item("Restore My Wallpaper", #selector(restoreWallpaper)))
        wpItem.submenu = wp
        menu.addItem(wpItem)
        menu.addItem(.separator())

        if !AXIsProcessTrusted() {
            menu.addItem(item("Enable Snow on the Dock…", #selector(enableDock)))
        }
        if #available(macOS 13.0, *) {
            menu.addItem(toggle("Launch at Login", SMAppService.mainApp.status == .enabled, #selector(toggleLogin)))
        }
        menu.addItem(item("Quit Drift", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    private func toggle(_ title: String, _ on: Bool, _ sel: Selector) -> NSMenuItem {
        let i = item(title, sel)
        i.state = on ? .on : .off
        return i
    }

    private func sliderItem(_ title: String, value: Double, min: Double, max: Double, tag: Int) -> NSMenuItem {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 44))
        let label = NSTextField(labelWithString: title)
        label.font = .menuFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.frame = NSRect(x: 20, y: 24, width: 200, height: 16)
        let s = NSSlider(value: value, minValue: min, maxValue: max, target: self, action: #selector(sliderChanged(_:)))
        s.tag = tag
        s.isContinuous = true
        s.controlSize = .small
        s.frame = NSRect(x: 18, y: 4, width: 204, height: 20)
        v.addSubview(label)
        v.addSubview(s)
        let i = NSMenuItem()
        i.view = v
        return i
    }

    @objc private func sliderChanged(_ s: NSSlider) {
        switch s.tag {
        case 0: settings.amount = s.doubleValue
        case 1: settings.wind = s.doubleValue
        default: settings.flakeSize = s.doubleValue
        }
    }

    @objc private func toggleEnabled() { settings.enabled.toggle(); applyEnabled() }
    @objc private func snowman() { activeScene?.buildSnowman() }
    @objc private func plantTree() { activeScene?.plantTree() }
    @objc private func removeTrees() { overlays.forEach { $0.scene.removeTrees() } }
    @objc private func plough() { mainScene?.callPlough() }
    @objc private func santa() { mainScene?.sendSanta() }
    @objc private func shake() { overlays.forEach { $0.scene.shakeAll() } }
    @objc private func toggleAccumulate() { settings.accumulate.toggle() }
    @objc private func toggleFox() { settings.fox.toggle() }
    @objc private func toggleSanta() { settings.santa.toggle() }
    @objc private func togglePlough() { settings.autoPlough.toggle() }

    @objc private func setWallpaper(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.wallpaper = id
        DispatchQueue.global(qos: .userInitiated).async {
            DispatchQueue.main.sync { Wallpapers.apply(id) }
        }
    }

    @objc private func restoreWallpaper() {
        settings.wallpaper = nil
        Wallpapers.restore()
    }

    @objc private func enableDock() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    @objc private func toggleLogin() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn't change Launch at Login"
            a.informativeText = "Move Drift.app to /Applications and try again.\n\(error.localizedDescription)"
            a.runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
