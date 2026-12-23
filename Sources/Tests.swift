import AppKit

/// Checks that need no permissions and never touch saved settings.
func selfTest() -> Bool {
    var ok = true
    func check(_ name: String, _ pass: Bool) { print(pass ? "PASS" : "FAIL", name); ok = ok && pass }
    let s = Settings(store: nil)
    s.setSpeed(.missionControl, 5)
    func released(motion: Int64, phase: Int64 = phaseEnded, own: Bool = false) -> [Double] {
        let e = makeSwipe(motion: motion, own: own)!
        e.setIntegerValueField(fPhase, value: phase)
        e.setDoubleValueField(fVelX, value: -2); e.setDoubleValueField(fVelY, value: -2)
        accelerate(e, s)
        return [e.getDoubleValueField(fVelX), e.getDoubleValueField(fVelY)]
    }
    check("mission control faster", released(motion: 2) == [-10, -10])
    check("mid-swipe untouched", released(motion: 2, phase: phaseChanged) == [-2, -2])
    check("pinch untouched", released(motion: 4) == [-2, -2])
    check("own events are marked", isOwn(makeSwipe()!) && !isOwn(makeSwipe(own: false)!))
    check("own events untouched", released(motion: 2, own: true) == [-2, -2])
    s.setOn(.missionControl, false)
    check("mission control off", released(motion: 2) == [-2, -2])

    check("flick goes on", landing(progress: 0.1, velocity: 3) == 1 && landing(progress: -0.1, velocity: -3) == -1)
    check("flick back returns", landing(progress: 0.4, velocity: -3) == 0)
    check("slow release picks the nearer side", landing(progress: 0.3, velocity: 0) == 0 && landing(progress: -0.7, velocity: 0) == -1)
    check("screen progress is sane", screenProgress >= 0.5 && screenProgress <= 3)
    let at = stride(from: 0.0, through: 0.12, by: 0.01).map { Glider.distance(at: $0, initial: 4, speed: 10) }
    let moves = zip(at.dropFirst(), at).map { $0 - $1 }
    check("starts at finger speed", abs(moves[0] - 0.04) < 0.01)
    check("never slows down", zip(moves.dropFirst(), moves).allSatisfy { $0 >= $1 - 1e-9 })
    check("constant speed at the end", abs(moves.last! - 0.1) < 1e-9)

    check("keyboard modes off by default", !Settings(store: nil).isOn(.arrows) && !Settings(store: nil).isOn(.commandTab))
    let k = Keyboard(s, Glider())
    func key(_ code: Int64, _ flags: CGEventFlags) -> Bool {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
        e.flags = flags
        return k.handle(.keyDown, e)
    }
    check("arrows pass when off", !key(keyLeft, .maskControl))
    s.setOn(.arrows, true)
    check("other keys pass", !key(0, .maskControl) && !key(keyLeft, []) && !key(keyLeft, [.maskControl, .maskShift]) && !key(keyTab, .maskCommand))

    let d = DisplaySpaces(id: "", spaces: [8, 5, 2531, 6], current: 5)
    check("steps right", steps(to: [6], on: d) == 2)
    check("steps left", steps(to: [8], on: d) == -1)
    check("already there", steps(to: [5, 6], on: d) == nil)
    check("other display", steps(to: [99], on: d) == nil)
    check("spaces readable", !displaySpaces().isEmpty)

    let v = ModeView(.arrows, s) {}
    v.slider.doubleValue = 17.4; v.moved()
    check("slider", s.speed(.arrows) == 17 && v.value.stringValue == "×17" && s.speed(.commandTab) == 10)
    v.box.state = .off; v.toggled()
    check("checkbox", !s.isOn(.arrows) && !v.slider.isEnabled)
    return ok
}

/// Needs Accessibility access: really switches Spaces and comes back. Writes a report to `path`.
func liveTest(_ app: App, path: String) {
    var out = ""
    func log(_ s: String) { out += s + "\n"; try? out.write(toFile: path, atomically: true, encoding: .utf8) }
    func index() -> Int { swipeDisplay().flatMap { d in d.spaces.firstIndex(of: d.current) } ?? -1 }
    func press(_ key: Int64, _ flags: CGEventFlags, down: Bool = true, type: CGEventType? = nil) {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: down) else { return }
        if let x = type { e.type = x }
        e.flags = flags
        e.post(tap: .cghidEventTap)
    }
    func wait(from: Int) -> Int {
        let t0 = Date()
        while index() == from, Date().timeIntervalSince(t0) < 2 { usleep(2000) }
        return Int(Date().timeIntervalSince(t0) * 1000)
    }
    let start = index(), count = swipeDisplay()?.spaces.count ?? 0
    log("spaces \(count) start \(start) arrows \(app.settings.isOn(.arrows)) commandTab \(app.settings.isOn(.commandTab))")
    let right = start + 1 < count
    var clean = 0
    for round in 1...3 {
        for dir in [right, !right] {
            let from = index(), t0 = Date()
            var last = from, seen: [String] = []
            press(dir ? keyRight : keyLeft, .maskControl); press(dir ? keyRight : keyLeft, .maskControl, down: false)
            while Date().timeIntervalSince(t0) < 1.3 {
                let i = index()
                if i != last { seen.append("\(last)->\(i) at \(Int(Date().timeIntervalSince(t0) * 1000)) ms"); last = i }
                usleep(2000)
            }
            if seen.count == 1, last == from + (dir ? 1 : -1) { clean += 1 }
            let gaps = app.glider.lastFrameGaps
            log("frames \(gaps.count), gap ms min \(String(format: "%.1f", gaps.min() ?? 0)) max \(String(format: "%.1f", gaps.max() ?? 0))")
            log("control-arrow \(round) \(dir ? "right" : "left"): \(seen.isEmpty ? "no change" : seen.joined(separator: ", "))")
        }
    }
    log("clean \(clean) of 6")
    for name in ["there", "back"] {
        let from = index(), front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        press(55, .maskCommand, type: .flagsChanged)
        press(keyTab, .maskCommand); press(keyTab, .maskCommand, down: false)
        usleep(400_000)
        let pick = app.keyboard.selectedApp()
        log("command-tab \(name): selected \(pick.map { "\($0) spaces \(targetSpaces(pid: $0))" } ?? "none")")
        press(55, [], down: false, type: .flagsChanged)
        let ms = wait(from: from)
        usleep(1_000_000)
        log("command-tab \(name): \(from) -> \(index()) in \(ms) ms, app changed \(front != NSWorkspace.shared.frontmostApplication?.localizedName)")
    }
    log("end \(index()) same as start \(index() == start)")
    log("DONE")
}

/// Finds the right screenProgress for this Mac: the closer it is, the less the Dock has left
/// to do after a gentle release, so the sooner it settles. Needs Accessibility access.
func calibrate(_ app: App, path: String) {
    var out = ""
    func log(_ s: String) { out += s + "\n"; try? out.write(toFile: path, atomically: true, encoding: .utf8) }
    func index() -> Int { swipeDisplay().flatMap { d in d.spaces.firstIndex(of: d.current) } ?? -1 }
    let start = index(), right = start + 1 < (swipeDisplay()?.spaces.count ?? 0)
    let trials = [1.10, 1.15, 1.20, 1.225, 1.25, 1.275, 1.30].map { ($0, 1.0) } + [(1.25, 6.0), (1.25, 15.0), (1.25, 30.0)]
    for (progress, velocity) in trials {
        calibration = (progress, velocity)
        var line = "progress \(progress) velocity \(velocity):"
        for dir in [right, !right] {
            var last = index(), flips: [String] = [], released: Date?
            let lock = NSLock()
            DispatchQueue.global(qos: .userInteractive).async {
                app.glider.swipe(right: dir, speed: 10)
                lock.lock(); released = Date(); lock.unlock()
            }
            let t0 = Date()
            while Date().timeIntervalSince(t0) < 1.6 {
                let i = index()
                if i != last {
                    lock.lock(); let r = released; lock.unlock()
                    flips.append("\(last)->\(i) " + (r.map { "\(Int(Date().timeIntervalSince($0) * 1000)) ms after release" } ?? "before release"))
                    last = i
                }
                usleep(2000)
            }
            line += "  [" + (flips.isEmpty ? "no change" : flips.joined(separator: ", ")) + "]"
        }
        log(line)
    }
    calibration = nil
    log("end \(index()) start \(start)")
    log("DONE")
}

/// Draws the menu rows for the README screenshot.
func render(to path: String) {
    let s = Settings(store: nil)
    s.setSpeed(.spaces, 14); s.setSpeed(.missionControl, 15); s.setOn(.arrows, true)
    let rows = Mode.allCases.map { ModeView($0, s) {} }
    let h = rows[0].frame.height
    let box = NSBox(frame: NSRect(x: 0, y: 0, width: rows[0].frame.width, height: h * CGFloat(rows.count) + 8))
    box.boxType = .custom; box.borderWidth = 0; box.contentViewMargins = .zero; box.fillColor = .windowBackgroundColor
    for (i, r) in rows.enumerated() {
        r.setFrameOrigin(NSPoint(x: 0, y: 4 + h * CGFloat(rows.count - 1 - i)))
        box.contentView!.addSubview(r)
    }
    let w = NSWindow(contentRect: box.frame, styleMask: .borderless, backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: .aqua)
    w.contentView = box
    let r = box.bitmapImageRepForCachingDisplay(in: box.bounds)!
    box.cacheDisplay(in: box.bounds, to: r)
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
