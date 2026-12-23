// Finding out which Space an app's window is on. These window server calls are
// private, but only read state.
import AppKit

@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ c: Int32) -> CFArray?
@_silgen_name("CGSCopySpacesForWindows") private func CGSCopySpacesForWindows(_ c: Int32, _ mask: Int32, _ windows: CFArray) -> CFArray?
@_silgen_name("_AXUIElementGetWindow") private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<UInt32>) -> AXError

struct DisplaySpaces { let id: String; let spaces: [UInt64]; let current: UInt64 }

func displaySpaces() -> [DisplaySpaces] {
    let raw = CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]] ?? []
    func sid(_ d: Any?) -> UInt64? { ((d as? [String: Any])?["ManagedSpaceID"] as? NSNumber)?.uint64Value }
    return raw.compactMap { d in
        guard let list = d["Spaces"] as? [Any], let cur = sid(d["Current Space"]) else { return nil }
        return DisplaySpaces(id: d["Display Identifier"] as? String ?? "", spaces: list.compactMap { sid($0) }, current: cur)
    }
}

/// The display a synthetic swipe would act on: the one under the pointer.
func swipeDisplay() -> DisplaySpaces? {
    let all = displaySpaces()
    if all.count <= 1 { return all.first }
    guard let point = CGEvent(source: nil)?.location else { return nil }
    var id: CGDirectDisplayID = 0, n: UInt32 = 0
    guard CGGetDisplaysWithPoint(point, 1, &id, &n) == .success, n > 0,
          let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
    let name = CFUUIDCreateString(nil, uuid) as String
    return all.first { $0.id == name }
}

func axValue(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func axElement(_ e: AXUIElement, _ name: String) -> AXUIElement? {
    guard let v = axValue(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

/// The Spaces holding the window that macOS would bring forward for this app.
func targetSpaces(pid: pid_t) -> [UInt64] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.1)
    guard let w = axElement(app, kAXMainWindowAttribute) ?? axElement(app, kAXFocusedWindowAttribute),
          axValue(w, kAXMinimizedAttribute) as? Bool != true else { return [] }
    var id: UInt32 = 0
    guard _AXUIElementGetWindow(w, &id) == .success, id != 0 else { return [] }
    let ids = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [NSNumber(value: id)] as CFArray) as? [NSNumber] ?? []
    return ids.map { $0.uint64Value }
}

/// Steps from the current Space to the target one: positive is right, 0 or nil means nothing to do.
func steps(to target: [UInt64], on d: DisplaySpaces) -> Int? {
    guard !target.contains(d.current), let from = d.spaces.firstIndex(of: d.current),
          let to = target.compactMap({ d.spaces.firstIndex(of: $0) }).first else { return nil }
    return to - from
}

/// Swipes step by step, waiting for each Space to arrive. Returns true when it got there.
@discardableResult
func travel(_ steps: Int, speed: Double, _ glider: Glider) -> Bool {
    for _ in 0..<abs(steps) {
        guard let before = swipeDisplay()?.current else { return false }
        glider.swipe(right: steps > 0, speed: speed)
        let deadline = Date().addingTimeInterval(0.6)
        while swipeDisplay()?.current == before {
            if Date() > deadline { return false }
            usleep(4000)
        }
    }
    return true
}
