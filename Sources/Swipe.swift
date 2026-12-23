// Reading, changing and creating the Dock swipe event. Its layout is not
// documented by Apple, so a macOS update may break this file.
import AppKit

private func field(_ n: UInt32) -> CGEventField { CGEventField(rawValue: n)! }
let fHIDType = field(110), fMotion = field(123), fProgress = field(124)
let fVelX = field(129), fVelY = field(130), fPhase = field(132)
private let fPhase2 = field(134)

let gestureEventType: UInt32 = 29, dockEventType: UInt32 = 30
let dockSwipe: Int64 = 23, horizontal: Int64 = 1, vertical: Int64 = 2
let phaseBegan: Int64 = 1, phaseChanged: Int64 = 2, phaseEnded: Int64 = 4

/// Marks events FastSwipe posts itself, so its own taps let them through.
let ownEvent: Int64 = 0x46535750
func isOwn(_ e: CGEvent) -> Bool { e.getIntegerValueField(.eventSourceUserData) == ownEvent }

/// Raises the release velocity of a real trackpad swipe into Mission Control.
@discardableResult
func accelerate(_ e: CGEvent, _ s: Settings) -> Bool {
    guard e.type.rawValue == dockEventType, !isOwn(e),
          e.getIntegerValueField(fHIDType) == dockSwipe,
          e.getIntegerValueField(fMotion) == vertical,
          e.getIntegerValueField(fPhase) == phaseEnded, s.isOn(.missionControl) else { return false }
    for f in [fVelX, fVelY] { e.setDoubleValueField(f, value: e.getDoubleValueField(f) * s.speed(.missionControl)) }
    return true
}

/// The own-event mark can be set only once per event, so swipes are always built from scratch.
func makeSwipe(motion: Int64 = horizontal, own: Bool = true) -> CGEvent? {
    guard let e = CGEvent(source: nil), let type = CGEventType(rawValue: dockEventType) else { return nil }
    e.type = type
    if own { e.setIntegerValueField(.eventSourceUserData, value: ownEvent) }
    e.setIntegerValueField(fHIDType, value: dockSwipe)
    e.setIntegerValueField(fMotion, value: motion)
    return e
}

/// Swipe progress that moves the picture by exactly one Space. Too low and the Dock jumps
/// over the rest, too high and the screen bounces back. Measured with --calibrate. To fine-tune:
/// defaults write io.github.dredd-png.fastswipe screenProgress -float 1.3125
var screenProgress: Double {
    if let c = calibration { return c.progress }
    let v = UserDefaults.standard.double(forKey: "screenProgress")
    return v >= 0.5 && v <= 3 ? v : 1.3125
}

/// Velocity reported when letting go at the end. Can be changed the same way.
var releaseVelocity: Double {
    if let c = calibration { return c.velocity }
    let v = UserDefaults.standard.double(forKey: "releaseVelocity")
    return v > 0 && v <= 400 ? v : 6
}

/// Set only while --calibrate runs.
var calibration: (progress: Double, velocity: Double)?

/// Where a released swipe should end up, in Spaces: -1 or 1 for the neighbour, 0 to go back.
/// `p` is in Spaces too.
func landing(progress p: Double, velocity v: Double) -> Double {
    if abs(v) > 0.3 { return v * p < 0 ? 0 : (v > 0 ? 1 : -1) }
    return abs(p) < 0.5 ? 0 : (p > 0 ? 1 : -1)
}

/// Finishes a Space swipe at constant speed, in place of the Dock's own ending that
/// slows down. The Dock follows swipe progress exactly while fingers are down, so
/// FastSwipe keeps the swipe "down", moves it to the end itself, then lets go.
final class Glider {
    /// Screens per second at slider value 1; x10 crosses a whole screen in 150 ms.
    static let screensPerSecond = 1 / 1.5
    private let queue = DispatchQueue(label: "glide", qos: .userInteractive)
    private let lock = NSLock()
    private var generation = 0
    private var timebase = mach_timebase_info_data_t()
    let frames = Frames()
    /// Milliseconds between frames of the last glide, for the live test.
    private(set) var lastFrameGaps: [Double] = []

    init() { mach_timebase_info(&timebase) }

    /// Called when fingers touch again: the running glide ends at once.
    func interrupt() { lock.lock(); generation += 1; lock.unlock() }
    private func current() -> Int { lock.lock(); defer { lock.unlock() }; return generation }

    private func post(_ phase: Int64, _ progress: Double, _ velocity: Double) {
        guard let e = makeSwipe() else { return }
        e.setIntegerValueField(fPhase, value: phase)
        e.setIntegerValueField(fPhase2, value: phase)
        e.setDoubleValueField(fProgress, value: progress)
        e.setDoubleValueField(fVelX, value: velocity)
        e.setDoubleValueField(fVelY, value: velocity)
        e.timestamp = mach_absolute_time() * UInt64(timebase.numer) / UInt64(timebase.denom)
        // Real swipes come with a plain gesture event. Without it the Dock overshoots and bounces back.
        if let g = CGEvent(source: nil), let type = CGEventType(rawValue: gestureEventType) {
            g.type = type
            g.setIntegerValueField(.eventSourceUserData, value: ownEvent)
            g.post(tap: .cgSessionEventTap)
        }
        e.post(tap: .cgSessionEventTap)
    }

    /// Distance covered after `t` seconds: a short blend from the fingers' own speed, then
    /// constant speed to the very end.
    static func distance(at t: Double, initial: Double, speed: Double) -> Double {
        let blend = 0.04
        let start = min(initial, speed)
        return t < blend ? start * t + (speed - start) * t * t / (2 * blend)
                         : (start + speed) / 2 * blend + speed * (t - blend)
    }

    private func run(from: Double, to: Double, initial: Double, speed: Double, generation g: Int) {
        frames.warmUp()
        frames.reset()
        let direction = to >= from ? 1.0 : -1.0, whole = abs(to - from)
        let start = DispatchTime.now().uptimeNanoseconds
        var times: [Double] = [], last = from
        while current() == g {
            let t = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            let d = Glider.distance(at: t, initial: initial, speed: speed)
            times.append(t)
            if d >= whole { last = to; post(phaseChanged, to, direction * speed); break }
            last = from + direction * d
            post(phaseChanged, last, direction * speed)
            frames.waitForNext()
        }
        // Below about 6 the Dock takes most of a second to settle; much higher gives a visible kick.
        post(phaseEnded, last, direction * releaseVelocity)
        lastFrameGaps = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }
    }

    /// Takes over a released trackpad swipe. Returns false to let macOS finish it.
    func takeOver(_ e: CGEvent, speed: Double) -> Bool {
        let p = e.getDoubleValueField(fProgress), v = e.getDoubleValueField(fVelX)
        let full = screenProgress, to = landing(progress: p / full, velocity: v)
        guard abs(p) < full else { return false }
        if to != 0 {   // at the first or last Space let macOS do its bounce
            guard let d = swipeDisplay(), let i = d.spaces.firstIndex(of: d.current),
                  d.spaces.indices.contains(i + Int(to)) else { return false }
        }
        let g = current(), rate = max(speed * Glider.screensPerSecond * full, min(abs(v), 12))
        queue.async { self.run(from: p, to: to * full, initial: abs(v), speed: rate, generation: g) }
        return true
    }

    /// A whole swipe to the neighbouring Space. Blocks until it is finished.
    func swipe(right: Bool, speed: Double) {
        queue.sync {
            let to = right ? 1.0 : -1.0
            let atEdge: Bool = {
                guard let d = swipeDisplay(), let i = d.spaces.firstIndex(of: d.current) else { return true }
                return !d.spaces.indices.contains(i + Int(to))
            }()
            if atEdge { return }
            post(phaseBegan, to * Double(Float.leastNonzeroMagnitude), 0)
            let full = screenProgress
            run(from: 0, to: to * full, initial: 0, speed: speed * Glider.screensPerSecond * full, generation: current())
        }
    }
}

/// Decides what to do with an event from the trackpad tap. True means it was taken over.
func handleSwipe(_ e: CGEvent, _ s: Settings, _ glider: Glider) -> Bool {
    guard e.type.rawValue == dockEventType, !isOwn(e), e.getIntegerValueField(fHIDType) == dockSwipe else { return false }
    let phase = e.getIntegerValueField(fPhase)
    if phase == phaseBegan {
        glider.interrupt()
        if s.isOn(.spaces) { glider.frames.warmUp() }
    }
    if e.getIntegerValueField(fMotion) == horizontal, phase == phaseEnded, s.isOn(.spaces) {
        return glider.takeOver(e, speed: s.speed(.spaces))
    }
    accelerate(e, s)
    return false
}
