import AppKit

/// Moves windows with a smooth lead-in. Stepping the real window through AX
/// frames makes the app re-layout on every step and looks choppy, so instead
/// the snap preview glides from the window to its destination (GPU-animated),
/// the window lands there in one move, and the preview fades away.
final class FrameAnimator {
    static let shared = FrameAnimator()

    private let glide: TimeInterval = 0.06
    private var pending: (window: Window, frame: CGRect)?
    private var work: DispatchWorkItem?

    /// `glide: false` moves right away, e.g. when a drag preview is already showing the target.
    func animate(_ w: Window, to target: CGRect, glide: Bool = true) {
        finish()
        guard glide else {
            w.setFrame(target)
            Overlay.shared.hide()
            return
        }
        pending = (w, target)
        Overlay.shared.show(flip(target), from: flip(w.frame))
        let work = DispatchWorkItem { [weak self] in self?.finish() }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + self.glide, execute: work)
    }

    /// Completes any pending move immediately.
    func finish() {
        work?.cancel()
        work = nil
        guard let pending else { return }
        self.pending = nil
        pending.window.setFrame(pending.frame)
        Overlay.shared.hide()
    }
}
