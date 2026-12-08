import Foundation

/// User preferences, cached in memory and saved to UserDefaults on change.
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    /// 0...1 how much snow falls
    var amount: Double { didSet { d.set(amount, forKey: "amount") } }
    /// 0...1 wind strength
    var wind: Double { didSet { d.set(wind, forKey: "wind") } }
    /// 0.5...2 flake size multiplier
    var flakeSize: Double { didSet { d.set(flakeSize, forKey: "flakeSize") } }
    var accumulate: Bool { didSet { d.set(accumulate, forKey: "accumulate") } }
    var fox: Bool { didSet { d.set(fox, forKey: "fox") } }
    var santa: Bool { didSet { d.set(santa, forKey: "santa") } }
    var autoPlough: Bool { didSet { d.set(autoPlough, forKey: "autoPlough") } }
    var wallpaper: String? { didSet { d.set(wallpaper, forKey: "wallpaper") } }

    private init() {
        let d = UserDefaults.standard
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
        func f(_ k: String, _ def: Double) -> Double { d.object(forKey: k) as? Double ?? def }
        enabled = b("enabled", true)
        amount = f("amount", 0.5)
        wind = f("wind", 0.35)
        flakeSize = f("flakeSize", 1.0)
        accumulate = b("accumulate", true)
        fox = b("fox", true)
        santa = b("santa", true)
        autoPlough = b("autoPlough", true)
        wallpaper = d.string(forKey: "wallpaper")
    }
}
