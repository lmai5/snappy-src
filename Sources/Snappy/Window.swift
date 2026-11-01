import AppKit
import ApplicationServices

/// Thin wrapper around an Accessibility window element. Frames are in AX
/// coordinates (origin at top-left of the primary display, y grows down).
struct Window: Hashable {
    let element: AXUIElement

    private static let systemWide: AXUIElement = {
        let el = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(el, 0.25)
        return el
    }()

    static func focused() -> Window? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        guard let el: AXUIElement = axApp.get(kAXFocusedWindowAttribute) else { return nil }
        return Window(element: el)
    }

    static func at(_ point: CGPoint) -> Window? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        if hit.get(kAXRoleAttribute) as String? == kAXWindowRole { return Window(element: hit) }
        guard let el: AXUIElement = hit.get(kAXWindowAttribute) else { return nil }
        return Window(element: el)
    }

    var isResizable: Bool {
        var settable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable)
        return settable.boolValue
    }

    var frame: CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        if let v: AXValue = element.get(kAXPositionAttribute) { AXValueGetValue(v, .cgPoint, &origin) }
        if let v: AXValue = element.get(kAXSizeAttribute) { AXValueGetValue(v, .cgSize, &size) }
        return CGRect(origin: origin, size: size)
    }

    func setFrame(_ r: CGRect) {
        // Some apps animate every AX change while "enhanced UI" is on; turn it off meanwhile.
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let app = AXUIElementCreateApplication(pid)
        let enhanced = app.get("AXEnhancedUserInterface") as Bool? ?? false
        if enhanced { app.set("AXEnhancedUserInterface", kCFBooleanFalse) }

        var origin = r.origin, size = r.size
        let pos = AXValueCreate(.cgPoint, &origin)!, sz = AXValueCreate(.cgSize, &size)!
        // size → position → size, so moving across displays isn't clamped by the old one
        element.set(kAXSizeAttribute, sz)
        element.set(kAXPositionAttribute, pos)
        element.set(kAXSizeAttribute, sz)

        if enhanced { app.set("AXEnhancedUserInterface", kCFBooleanTrue) }
    }

    /// Position and size only; used for intermediate animation frames.
    func setFrameQuick(_ r: CGRect) {
        var origin = r.origin, size = r.size
        element.set(kAXPositionAttribute, AXValueCreate(.cgPoint, &origin)!)
        element.set(kAXSizeAttribute, AXValueCreate(.cgSize, &size)!)
    }

    func minimize() { element.set(kAXMinimizedAttribute, kCFBooleanTrue) }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    var title: String { element.get(kAXTitleAttribute) ?? "" }
    var isMinimized: Bool { element.get(kAXMinimizedAttribute) ?? false }

    /// Brings only this window to the front, leaving the app's other windows where they are.
    func focus(windowID: CGWindowID) {
        if !SkyLight.focus(pid: pid, windowID: windowID) {
            // Fallback: activates the whole app, which raises all of its windows.
            AXUIElementCreateApplication(pid).set(kAXFrontmostAttribute, kCFBooleanTrue)
        }
        element.set(kAXMainAttribute, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    static func windows(of pid: pid_t) -> [Window] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let list: [AXUIElement]? = app.get(kAXWindowsAttribute)
        return list?.map(Window.init) ?? []
    }

    static func == (a: Window, b: Window) -> Bool { CFEqual(a.element, b.element) }
    func hash(into h: inout Hasher) { h.combine(CFHash(element)) }
}

/// Live window-server info, front to back, in top-left coordinates.
/// Unlike AX frames, these update during a title-bar drag. No Screen Recording permission needed.
enum WindowServer {
    struct Entry {
        let id: CGWindowID
        let pid: pid_t
        let bounds: CGRect
    }

    /// Normal-level on-screen windows of other apps.
    static func onScreen() -> [Entry] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = getpid()
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = bounds(info) else { return nil }
            return Entry(id: id, pid: pid, bounds: bounds)
        }
    }

    static func bounds(of id: CGWindowID) -> CGRect? {
        (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first.flatMap(bounds)
    }

    private static func bounds(_ info: [String: Any]) -> CGRect? {
        guard let dict = info[kCGWindowBounds as String] as! CFDictionary? else { return nil }
        return CGRect(dictionaryRepresentation: dict)
    }
}

private extension AXUIElement {
    func get<T>(_ attr: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attr as CFString, &value) == .success else { return nil }
        return value as? T
    }

    func set(_ attr: String, _ value: CFTypeRef) {
        AXUIElementSetAttributeValue(self, attr as CFString, value)
    }
}
