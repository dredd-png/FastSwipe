import AppKit
import ServiceManagement

/// One mode in the menu: a checkbox, the current speed and a slider.
final class ModeView: NSView {
    let mode: Mode, settings: Settings, changed: () -> Void
    let box = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let value = NSTextField(labelWithString: "")
    let slider = NSSlider(value: 1, minValue: minSpeed, maxValue: maxSpeed, target: nil, action: nil)

    init(_ mode: Mode, _ settings: Settings, changed: @escaping () -> Void) {
        self.mode = mode; self.settings = settings; self.changed = changed
        super.init(frame: NSRect(x: 0, y: 0, width: 290, height: 54))
        box.title = t(mode.rawValue)
        box.font = .menuFont(ofSize: 0)
        box.frame = NSRect(x: 14, y: 29, width: 218, height: 20)
        box.target = self; box.action = #selector(toggled)
        value.alignment = .right
        value.font = .menuFont(ofSize: 0)
        value.frame = NSRect(x: 232, y: 29, width: 44, height: 18)
        slider.frame = NSRect(x: 12, y: 5, width: 266, height: 22)
        slider.isContinuous = true
        slider.target = self; slider.action = #selector(moved)
        slider.setAccessibilityLabel(box.title)
        [box, value, slider].forEach(addSubview)
        slider.doubleValue = settings.speed(mode)
        show()
    }
    required init?(coder: NSCoder) { fatalError() }
    func show() {
        let on = settings.isOn(mode)
        box.state = on ? .on : .off
        slider.isEnabled = on
        value.stringValue = "×\(Int(settings.speed(mode)))"
        value.textColor = on ? .labelColor : .disabledControlTextColor
    }
    @objc func moved() { settings.setSpeed(mode, slider.doubleValue); show() }
    @objc func toggled() { settings.setOn(mode, box.state == .on); show(); changed() }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let settings: Settings
    let glider = Glider()
    lazy var keyboard = Keyboard(settings, glider)
    var swipeTap: CFMachPort?
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let grant = NSMenuItem(title: t("openSettings"), action: #selector(openSettings), keyEquivalent: "")
    let login = NSMenuItem(title: t("openAtLogin"), action: #selector(flipLogin), keyEquivalent: "")
    var activity: NSObjectProtocol?
    var onReady: (() -> Void)?

    init(_ s: Settings) { settings = s }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Keep macOS from napping the app: a napping event tap would delay swipes.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Swipe handling")
        item.button?.image = NSImage(systemSymbolName: "hare", accessibilityDescription: "FastSwipe")
        let m = NSMenu()
        m.delegate = self
        grant.target = self; login.target = self
        m.addItem(status)
        m.addItem(grant)
        m.addItem(.separator())
        for mode in Mode.allCases {
            let row = NSMenuItem()
            row.view = ModeView(mode, settings) { [weak self] in self?.updateKeyboardTap() }
            m.addItem(row)
        }
        m.addItem(.separator())
        if #available(macOS 13, *) { m.addItem(login) }
        m.addItem(withTitle: t("quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = m
        _ = keyboard
        refresh()
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            guard AXIsProcessTrusted(), self.startSwipeTap() else { return }
            timer.invalidate()
            self.updateKeyboardTap()
            self.refresh()
            self.onReady?()
        }
    }

    func startSwipeTap() -> Bool {
        swipeTap = makeTap(mask: CGEventMask(1) << CGEventMask(dockEventType), owner: self) { _, type, event, ref in
            let me = Unmanaged<App>.fromOpaque(ref!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = me.swipeTap { CGEvent.tapEnable(tap: port, enable: true) }
            } else if handleSwipe(event, me.settings, me.glider) { return nil }
            return Unmanaged.passUnretained(event)
        }
        return swipeTap != nil
    }

    /// The keyboard tap runs only while a keyboard mode is on.
    func updateKeyboardTap() {
        guard swipeTap != nil else { return }
        let wanted = settings.isOn(.arrows) || settings.isOn(.commandTab)
        if wanted, keyboard.tap == nil {
            let mask = CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue) | CGEventMask(1) << CGEventMask(CGEventType.flagsChanged.rawValue)
            keyboard.tap = makeTap(mask: mask, owner: keyboard) { _, type, event, ref in
                let me = Unmanaged<Keyboard>.fromOpaque(ref!).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let port = me.tap, me.settings.isOn(.arrows) || me.settings.isOn(.commandTab) { CGEvent.tapEnable(tap: port, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }
        }
        if let port = keyboard.tap { CGEvent.tapEnable(tap: port, enable: wanted) }
    }

    /// Creates a tap on its own thread, so the menu never holds up an event.
    func makeTap(mask: CGEventMask, owner: AnyObject, callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(owner).toOpaque()) else { return nil }
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return port
    }

    func refresh() {
        status.title = t(swipeTap == nil ? "needsAccess" : "working")
        grant.isHidden = swipeTap != nil
        if #available(macOS 13, *) { login.state = SMAppService.mainApp.status == .enabled ? .on : .off }
    }
    func menuWillOpen(_ menu: NSMenu) { refresh() }
    @objc func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc func flipLogin() {
        guard #available(macOS 13, *) else { return }
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
        refresh()
    }
}
