// Control-arrow and Command-Tab. The keyboard tap exists only while one of
// these modes is on. It compares each key with Tab, Escape and the two arrows
// and passes everything else on; keys are never stored or sent anywhere.
import AppKit

let keyTab: Int64 = 48, keyEscape: Int64 = 53, keyLeft: Int64 = 123, keyRight: Int64 = 124

final class Keyboard {
    let settings: Settings, glider: Glider
    var tap: CFMachPort?
    private var switching = false            // Command-Tab panel is open (tap thread only)
    private var history: [pid_t] = []        // most recently used apps, newest first
    private let lock = NSLock()
    private let work = DispatchQueue(label: "swipes", qos: .userInteractive)

    init(_ s: Settings, _ g: Glider) {
        settings = s; glider = g
        if let p = NSWorkspace.shared.frontmostApplication?.processIdentifier { history = [p] }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak self] n in
            guard let self = self, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            self.history.removeAll { $0 == a.processIdentifier }
            self.history.insert(a.processIdentifier, at: 0)
            self.history = Array(self.history.prefix(2))
        }
    }

    /// Respect System Settings: leave the arrows alone when their Mission Control
    /// shortcut is off or uses other keys.
    static func arrowShortcutIsStandard(_ id: String, key: Int64) -> Bool {
        let all = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        guard let entry = all?[id] as? [String: Any] else { return true }
        if (entry["enabled"] as? NSNumber)?.boolValue == false { return false }
        guard let p = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber], p.count == 3 else { return true }
        let mods = p[2].uint64Value & (CGEventFlags.maskControl.rawValue | CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskShift.rawValue)
        return p[1].int64Value == key && mods == CGEventFlags.maskControl.rawValue
    }

    /// Returns true when the event was taken over and must not reach the system.
    func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if isOwn(e) { return false }
        let mods = e.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
        if type == .keyDown {
            let key = e.getIntegerValueField(.keyboardEventKeycode)
            if key == keyTab, mods.contains(.maskCommand), !mods.contains(.maskControl), !mods.contains(.maskAlternate) {
                switching = settings.isOn(.commandTab)
            } else if key == keyEscape { switching = false }
            guard key == keyLeft || key == keyRight, mods == .maskControl, settings.isOn(.arrows),
                  Keyboard.arrowShortcutIsStandard(key == keyLeft ? "79" : "81", key: key) else { return false }
            if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                let speed = settings.speed(.arrows)
                work.async { self.glider.swipe(right: key == keyRight, speed: speed) }
            }
            return true
        }
        guard type == .flagsChanged, switching, !mods.contains(.maskCommand), let release = e.copy() else { return false }
        switching = false
        release.setIntegerValueField(.eventSourceUserData, value: ownEvent)
        work.async {
            self.goToSelectedApp()
            release.post(tap: .cghidEventTap)   // always let go of Command, whatever happened above
        }
        return true
    }

    /// Moves to the Space of the app picked in the Command-Tab panel. When anything
    /// is unclear it does nothing and macOS switches with its usual animation.
    @discardableResult
    func goToSelectedApp() -> String {
        guard let pid = selectedApp() else { return "no selection" }
        guard let d = swipeDisplay() else { return "no display" }
        let target = targetSpaces(pid: pid)
        guard let n = steps(to: target, on: d) else { return "nothing to do, target \(target)" }
        return "steps \(n) arrived \(travel(n, speed: settings.speed(.commandTab), glider))"
    }

    func selectedApp() -> pid_t? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.15)
        let lists = axValue(app, kAXChildrenAttribute) as? [AXUIElement] ?? []
        if let list = lists.first(where: { axValue($0, kAXSubroleAttribute) as? String == "AXProcessSwitcherList" }) {
            guard let item = (axValue(list, kAXSelectedChildrenAttribute) as? [AXUIElement])?.first,
                  let title = axValue(item, kAXTitleAttribute) as? String else { return nil }
            let matches = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.localizedName == title }
            return matches.count == 1 ? matches[0].processIdentifier : nil
        }
        // A quick tap never opens the panel: macOS goes to the previous app.
        lock.lock(); defer { lock.unlock() }
        return history.count == 2 ? history[1] : nil
    }
}
