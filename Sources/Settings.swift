import Foundation

func t(_ key: String) -> String { NSLocalizedString(key, comment: "") }

/// The four ways of moving around that can be sped up, each with its own switch and speed.
enum Mode: String, CaseIterable {
    case spaces, missionControl, arrows, commandTab
    /// The keyboard modes need a keyboard event tap, so they are off until the user turns them on.
    var onByDefault: Bool { self == .spaces || self == .missionControl }
}

let minSpeed = 1.0, maxSpeed = 40.0
func clampSpeed(_ v: Double) -> Double { min(maxSpeed, max(minSpeed, v.rounded())) }

/// Shared between the menu (main thread) and the event tap threads.
final class Settings {
    private let lock = NSLock()
    private var speeds: [Mode: Double] = [:]
    private var on: [Mode: Bool] = [:]
    private let store: UserDefaults?

    /// Pass nil to keep everything in memory (used by the self-test).
    init(store: UserDefaults?) {
        self.store = store
        for m in Mode.allCases {
            speeds[m] = clampSpeed(store?.object(forKey: m.rawValue + "Speed") == nil ? 10 : store!.double(forKey: m.rawValue + "Speed"))
            on[m] = store?.object(forKey: m.rawValue + "On") as? Bool ?? m.onByDefault
        }
    }
    func speed(_ m: Mode) -> Double { lock.lock(); defer { lock.unlock() }; return speeds[m]! }
    func isOn(_ m: Mode) -> Bool { lock.lock(); defer { lock.unlock() }; return on[m]! }
    func setSpeed(_ m: Mode, _ v: Double) {
        let v = clampSpeed(v)
        lock.lock(); speeds[m] = v; lock.unlock()
        store?.set(v, forKey: m.rawValue + "Speed")
    }
    func setOn(_ m: Mode, _ v: Bool) {
        lock.lock(); on[m] = v; lock.unlock()
        store?.set(v, forKey: m.rawValue + "On")
    }
}
