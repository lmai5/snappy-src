import AppKit

enum Snap: CaseIterable {
    case left, right, topLeft, topRight, bottomLeft, bottomRight, maximize

    var mirrored: Snap {
        switch self {
        case .left: .right
        case .right: .left
        case .topLeft: .topRight
        case .topRight: .topLeft
        case .bottomLeft: .bottomRight
        case .bottomRight: .bottomLeft
        case .maximize: .maximize
        }
    }

    var isLeftSide: Bool { self == .left || self == .topLeft || self == .bottomLeft }
    var isRightSide: Bool { self == .right || self == .topRight || self == .bottomRight }

    /// Target rect in AppKit coordinates for the given visible frame.
    func rect(in v: CGRect) -> CGRect {
        let hw = (v.width / 2).rounded(.down), hh = (v.height / 2).rounded(.down)
        let l = CGRect(x: v.minX, y: v.minY, width: hw, height: v.height)
        let r = CGRect(x: v.minX + hw, y: v.minY, width: v.width - hw, height: v.height)
        switch self {
        case .maximize: return v
        case .left: return l
        case .right: return r
        case .bottomLeft: return CGRect(x: l.minX, y: v.minY, width: l.width, height: hh)
        case .bottomRight: return CGRect(x: r.minX, y: v.minY, width: r.width, height: hh)
        case .topLeft: return CGRect(x: l.minX, y: v.minY + hh, width: l.width, height: v.height - hh)
        case .topRight: return CGRect(x: r.minX, y: v.minY + hh, width: r.width, height: v.height - hh)
        }
    }
}

enum Arrow { case left, right, up, down }

/// Converts between AppKit (bottom-left origin) and AX (top-left origin) coordinates.
/// The transform is its own inverse.
func flip(_ r: CGRect) -> CGRect {
    let h = NSScreen.screens.first?.frame.height ?? 0
    return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
}

func flip(_ p: CGPoint) -> CGPoint {
    CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
}

final class Snapper {
    static let shared = Snapper()

    /// Frames (AX coords) windows had before we snapped them.
    private var restoreFrames: [Window: CGRect] = [:]

    /// `assist` offers the other windows for the remaining half afterwards.
    func snap(_ w: Window, to snap: Snap, on screen: NSScreen, glide: Bool = true, assist: Bool = false) {
        FrameAnimator.shared.finish() // so we read the window's real frame, not a mid-animation one
        let f = w.frame
        if current(f, on: screen) == nil {
            if restoreFrames.count > 64 { restoreFrames.removeAll() }
            restoreFrames[w] = f
        }
        FrameAnimator.shared.animate(w, to: flip(snap.rect(in: screen.visibleFrame)), glide: glide)
        if assist { SnapAssist.shared.offer(excluding: w, snap: snap, screen: screen) }
    }

    func restore(_ w: Window) {
        FrameAnimator.shared.finish()
        guard let saved = restoreFrames.removeValue(forKey: w) else { return }
        var target = saved
        // If the window has changed displays since, center the old size on the new one.
        if let now = screen(for: w.frame), screen(for: saved) != now {
            let v = flip(now.visibleFrame)
            target.origin = CGPoint(x: v.midX - saved.width / 2, y: v.midY - saved.height / 2)
        }
        FrameAnimator.shared.animate(w, to: target)
    }

    /// Called when the user starts dragging a snapped window: restore its old
    /// size, keeping the same relative spot of the title bar under the cursor.
    func unsnapForDrag(_ w: Window, cursor: CGPoint) {
        FrameAnimator.shared.finish()
        SnapAssist.shared.dismiss()
        guard let saved = restoreFrames[w] else { return }
        let f = w.frame
        guard let screen = screen(for: f), current(f, on: screen) != nil else { return }
        restoreFrames[w] = nil
        let ratio = f.width > 0 ? (cursor.x - f.minX) / f.width : 0.5
        w.setFrame(CGRect(x: cursor.x - saved.width * ratio, y: f.minY, width: saved.width, height: saved.height))
    }

    /// Windows-style Win+Arrow behaviour.
    func handle(_ arrow: Arrow) {
        FrameAnimator.shared.finish()
        guard let w = Window.focused() else { return }
        let f = w.frame
        guard let screen = screen(for: f) else { return }
        let cur = current(f, on: screen)

        switch arrow {
        case .left, .right:
            let toLeft = arrow == .left
            let half: Snap = toLeft ? .left : .right
            guard let cur, cur != .maximize else { return snap(w, to: half, on: screen) }
            if toLeft ? cur.isLeftSide : cur.isRightSide {
                // Already on this side: continue onto the neighbouring display.
                if let next = neighbor(of: screen, toLeft: toLeft) { snap(w, to: cur.mirrored, on: next) }
            } else {
                // On the other side: jump straight across (halves and quarters alike).
                snap(w, to: cur.mirrored, on: screen)
            }

        case .up:
            switch cur {
            case .left: snap(w, to: .topLeft, on: screen)
            case .right: snap(w, to: .topRight, on: screen)
            case .bottomLeft: snap(w, to: .left, on: screen)
            case .bottomRight: snap(w, to: .right, on: screen)
            case .maximize: break
            default: snap(w, to: .maximize, on: screen)
            }

        case .down:
            switch cur {
            case .left: snap(w, to: .bottomLeft, on: screen)
            case .right: snap(w, to: .bottomRight, on: screen)
            case .topLeft: snap(w, to: .left, on: screen)
            case .topRight: snap(w, to: .right, on: screen)
            case .maximize where restoreFrames[w] != nil: restore(w)
            default: w.minimize()
            }
        }
    }

    func maximize() {
        guard let w = Window.focused(), let screen = screen(for: w.frame) else { return }
        snap(w, to: .maximize, on: screen)
    }

    /// Win+Shift+Arrow: move the window to the neighbouring display.
    func moveToDisplay(toLeft: Bool) {
        FrameAnimator.shared.finish()
        guard let w = Window.focused() else { return }
        let f = w.frame
        guard let screen = screen(for: f), let next = neighbor(of: screen, toLeft: toLeft) else { return }
        if let cur = current(f, on: screen) { return snap(w, to: cur, on: next) }
        let from = flip(screen.visibleFrame), to = flip(next.visibleFrame)
        let x = to.minX + (f.minX - from.minX) / from.width * to.width
        let y = to.minY + (f.minY - from.minY) / from.height * to.height
        FrameAnimator.shared.animate(w, to: CGRect(x: x, y: y, width: min(f.width, to.width), height: min(f.height, to.height)))
    }

    // MARK: - Helpers

    private func current(_ f: CGRect, on screen: NSScreen) -> Snap? {
        let v = screen.visibleFrame
        let tol: CGFloat = 20 // apps like terminals round their size to a grid
        return Snap.allCases.first { s in
            let r = flip(s.rect(in: v))
            return abs(r.minX - f.minX) < tol && abs(r.minY - f.minY) < tol
                && abs(r.width - f.width) < tol && abs(r.height - f.height) < tol
        }
    }

    func screen(for axFrame: CGRect) -> NSScreen? {
        let r = flip(axFrame)
        return NSScreen.screens.max { a, b in
            let ia = a.frame.intersection(r), ib = b.frame.intersection(r)
            return ia.width * ia.height < ib.width * ib.height
        } ?? NSScreen.main
    }

    private func neighbor(of screen: NSScreen, toLeft: Bool) -> NSScreen? {
        let mid = screen.frame.midX
        let candidates = NSScreen.screens.filter { toLeft ? $0.frame.midX < mid : $0.frame.midX > mid }
        return candidates.min { abs($0.frame.midX - mid) < abs($1.frame.midX - mid) }
    }
}
