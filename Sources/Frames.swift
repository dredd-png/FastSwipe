// Ticks once per screen refresh, so every frame gets exactly one new position.
import AppKit
import CoreVideo

final class Frames {
    private var link: CVDisplayLink?
    private let tick = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var stopAt = Date.distantPast

    init() {
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        guard let link = link else { return }
        CVDisplayLinkSetOutputHandler(link) { [weak self] link, _, _, _, _ in
            guard let self = self else { return kCVReturnSuccess }
            self.lock.lock(); let idle = Date() > self.stopAt; self.lock.unlock()
            if idle { DispatchQueue.global().async { self.stopIfIdle() } }
            self.tick.signal()
            return kCVReturnSuccess
        }
    }
    /// Starting takes a moment, so this is called as soon as fingers touch the trackpad.
    func warmUp() {
        guard let link = link else { return }
        lock.lock(); stopAt = Date().addingTimeInterval(2); lock.unlock()
        if !CVDisplayLinkIsRunning(link) {
            var id = CGMainDisplayID(), n: UInt32 = 0
            if let p = CGEvent(source: nil)?.location { CGGetDisplaysWithPoint(p, 1, &id, &n) }
            CVDisplayLinkSetCurrentCGDisplay(link, id)
            CVDisplayLinkStart(link)
        }
    }
    private func stopIfIdle() {
        lock.lock(); let idle = Date() > stopAt; lock.unlock()
        if idle, let link = link, CVDisplayLinkIsRunning(link) { CVDisplayLinkStop(link) }
    }
    /// Forget refreshes that happened before the glide.
    func reset() { while tick.wait(timeout: .now()) == .success {} }
    func waitForNext() { _ = tick.wait(timeout: .now() + 0.02) }
}
