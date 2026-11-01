import AppKit
import os

private let log = Logger(subsystem: "com.snappy.Snappy", category: "drag")

/// Aero Snap: drag a window to a screen edge or corner and drop it to snap.
/// Uses a passive global mouse monitor; Accessibility is only queried at the
/// beginning of a drag to find out whether a window is being moved.
final class DragSnapper {
    private enum State { case idle, pending, ignoring, moving(Window) }

    private var monitor: Any?
    private var state = State.idle
    private var downPoint = CGPoint.zero
    private var probe: (window: Window, id: CGWindowID, bounds: CGRect)?
    private var probeChecks = 0
    private var zone: (snap: Snap, screen: NSScreen)?
    private let overlay = Overlay.shared

    private let edge: CGFloat = 5
    private let corner: CGFloat = 80

    /// Checked at the start of each drag, e.g. so snapping stops when the trial ends.
    var isAllowed: () -> Bool = { true }

    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
            guard let self else { return }
            switch e.type {
            case .leftMouseDown: self.mouseDown()
            case .leftMouseDragged: self.mouseDragged()
            case .leftMouseUp: self.mouseUp()
            default: break
            }
        }
    }

    private func mouseDown() {
        log.debug("mouse down")
        state = isAllowed() ? .pending : .ignoring
        probe = nil
        probeChecks = 0
        downPoint = NSEvent.mouseLocation
    }

    private func mouseDragged() {
        let p = NSEvent.mouseLocation
        switch state {
        case .idle, .ignoring:
            return
        case .pending:
            if let probe {
                // The AX frame isn't updated until a title-bar drag ends; the window server's is live.
                guard let f = WindowServer.bounds(of: probe.id) else { state = .ignoring; return }
                if f.origin != probe.bounds.origin && f.size == probe.bounds.size {
                    log.debug("window move detected")
                    state = .moving(probe.window)
                    Snapper.shared.unsnapForDrag(probe.window, cursor: flip(p))
                } else {
                    probeChecks += 1
                    if probeChecks > 10 { // text selection, resize, etc.
                        log.debug("not a window move")
                        state = .ignoring
                    }
                }
            } else if hypot(p.x - downPoint.x, p.y - downPoint.y) > 3 {
                // Hit-test under the cursor; some title bars don't expose their window, so fall back to the focused one.
                let point = flip(p)
                guard let entry = WindowServer.onScreen().first(where: { $0.bounds.contains(point) }),
                      let w = Window.at(point) ?? Window.focused(), w.isResizable else {
                    log.debug("no resizable window under cursor (trusted: \(AXIsProcessTrusted()))")
                    state = .ignoring
                    return
                }
                probe = (w, entry.id, entry.bounds)
            }
        case .moving:
            let z = zoneAt(p)
            guard z?.snap != zone?.snap || z?.screen != zone?.screen else { return }
            zone = z
            if let z {
                // The preview grows out of the dragged window.
                let start = probe.flatMap { WindowServer.bounds(of: $0.id) }.map(flip)
                overlay.show(z.snap.rect(in: z.screen.visibleFrame), from: start)
            } else {
                overlay.hide()
            }
        }
    }

    private func mouseUp() {
        if case .moving(let w) = state, let zone {
            log.debug("snapping on drop")
            Snapper.shared.snap(w, to: zone.snap, on: zone.screen, glide: false, assist: true)
        }
        overlay.hide()
        state = .idle
        probe = nil
        zone = nil
    }

    private func zoneAt(_ p: CGPoint) -> (snap: Snap, screen: NSScreen)? {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return nil }
        let f = screen.frame
        // An edge shared with another display isn't a snap edge.
        func open(_ x: CGFloat, _ y: CGFloat) -> Bool {
            !NSScreen.screens.contains { $0 != screen && NSMouseInRect(CGPoint(x: x, y: y), $0.frame, false) }
        }
        let left = p.x <= f.minX + edge && open(f.minX - 10, p.y)
        let right = p.x >= f.maxX - edge && open(f.maxX + 10, p.y)
        let top = p.y >= f.maxY - edge && open(p.x, f.maxY + 10)
        let bottom = p.y <= f.minY + edge && open(p.x, f.minY - 10)
        let nearTop = p.y >= f.maxY - corner, nearBottom = p.y <= f.minY + corner
        let nearLeft = p.x <= f.minX + corner, nearRight = p.x >= f.maxX - corner

        let snap: Snap?
        if left || (nearLeft && (top || bottom)) {
            snap = nearTop ? .topLeft : nearBottom ? .bottomLeft : .left
        } else if right || (nearRight && (top || bottom)) {
            snap = nearTop ? .topRight : nearBottom ? .bottomRight : .right
        } else if top {
            snap = .maximize
        } else {
            snap = nil
        }
        return snap.map { ($0, screen) }
    }
}

/// Translucent preview of where the window will land.
final class Overlay {
    static let shared = Overlay()

    private var generation = 0 // lets a new show() cancel a pending fade-out

    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        w.contentView = makeBlurView()
        return w
    }()

    func show(_ rect: CGRect, from start: CGRect?) {
        generation += 1
        let target = rect.insetBy(dx: 6, dy: 6)
        if !window.isVisible {
            window.setFrame(start ?? target, display: false)
            window.alphaValue = 0
            window.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.06
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(target, display: true)
            window.animator().alphaValue = 1
        }
    }

    func hide() {
        guard window.isVisible else { return }
        generation += 1
        let gen = generation
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.06
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.generation == gen else { return }
            self.window.orderOut(nil)
        })
    }
}

func makeBlurView() -> NSVisualEffectView {
    let v = NSVisualEffectView()
    v.material = .hudWindow
    v.blendingMode = .behindWindow
    v.state = .active
    v.wantsLayer = true
    v.layer?.cornerRadius = 10
    v.layer?.masksToBounds = true
    v.layer?.borderWidth = 1
    v.layer?.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor
    return v
}
