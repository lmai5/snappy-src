import AppKit
import ScreenCaptureKit

/// Windows' Snap Assist: after snapping a window to one half, offer the other
/// open windows for the remaining half. Built only while it's on screen.
final class SnapAssist {
    static let shared = SnapAssist()

    struct Candidate {
        let window: Window
        let id: CGWindowID
        let size: CGSize
        let title: String
        let icon: NSImage?
    }

    private var panel: AssistPanel?
    private var clickMonitor: Any?
    private var activationObserver: NSObjectProtocol?

    func offer(excluding snapped: Window, snap: Snap, screen: NSScreen) {
        dismiss()
        guard snap == .left || snap == .right else { return }
        let candidates = Self.candidates(excluding: snapped)
        guard !candidates.isEmpty else { return }

        let target = snap.mirrored
        let frame = target.rect(in: screen.visibleFrame).insetBy(dx: 8, dy: 8)
        let panel = AssistPanel(frame: frame, candidates: candidates) { [weak self] c in
            self?.dismiss()
            Snapper.shared.snap(c.window, to: target, on: screen, glide: false)
            c.window.focus(windowID: c.id)
        }
        panel.onCancel = { [weak self] in self?.dismiss() }
        panel.present()
        self.panel = panel

        // Clicking anywhere else or switching apps dismisses it, like on Windows.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.dismiss() }
    }

    func dismiss() {
        panel?.fadeOut()
        panel = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
    }

    /// Visible windows on the current Space, front to back. AX windows are
    /// matched to the window server's on-screen list by owner and frame.
    private static func candidates(excluding snapped: Window) -> [Candidate] {
        let onScreen = WindowServer.onScreen()
        var found: [(order: Int, candidate: Candidate)] = []
        for pid in Set(onScreen.map(\.pid)) {
            let app = NSRunningApplication(processIdentifier: pid)
            guard app?.activationPolicy == .regular else { continue }
            for w in Window.windows(of: pid) where w != snapped && w.isResizable && !w.isMinimized {
                let f = w.frame
                guard let order = onScreen.firstIndex(where: { e in
                    e.pid == pid && abs(e.bounds.minX - f.minX) < 2 && abs(e.bounds.minY - f.minY) < 2
                        && abs(e.bounds.width - f.width) < 2 && abs(e.bounds.height - f.height) < 2
                }) else { continue }
                let title = w.title.isEmpty ? (app?.localizedName ?? "") : w.title
                found.append((order, Candidate(window: w, id: onScreen[order].id, size: f.size, title: title, icon: app?.icon)))
            }
        }
        return found.sorted { $0.order < $1.order }.map(\.candidate)
    }
}

final class AssistPanel: NSPanel {
    var onCancel: (() -> Void)?
    private var cards: [WindowCard] = []
    private var selected: Int? {
        didSet {
            if let oldValue, oldValue < cards.count { cards[oldValue].isSelected = false }
            if let selected { cards[selected].isSelected = true }
        }
    }

    init(frame: CGRect, candidates: [SnapAssist.Candidate], onPick: @escaping (SnapAssist.Candidate) -> Void) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isReleasedWhenClosed = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]

        let backdrop = AssistBackdrop(frame: CGRect(origin: .zero, size: frame.size))
        backdrop.onClick = { [weak self] in self?.onCancel?() }
        contentView = backdrop

        let frames = Self.layout(candidates.map(\.size), in: backdrop.bounds.insetBy(dx: 28, dy: 28))
        var thumbSizes: [CGWindowID: CGSize] = [:]
        var cardsByID: [CGWindowID: WindowCard] = [:]
        for (c, rect) in zip(candidates, frames) where rect != .zero {
            let card = WindowCard(c, frame: rect)
            let index = cards.count
            card.onPick = { onPick(c) }
            card.onHover = { [weak self] in self?.selected = index }
            backdrop.addSubview(card)
            cards.append(card)
            cardsByID[c.id] = card
            thumbSizes[c.id] = card.thumbnailSize
        }
        Thumbnailer.capture(thumbSizes) { id, image in cardsByID[id]?.setThumbnail(image) }
    }

    /// Flow layout: cards keep their window's shape, rows are centered, and
    /// the thumbnail height shrinks until everything fits.
    private static func layout(_ sizes: [CGSize], in area: CGRect) -> [CGRect] {
        let gap: CGFloat = 16
        for h in stride(from: CGFloat(220), through: 60, by: -10) {
            let cardSizes = sizes.map { s -> CGSize in
                let aspect = s.height > 0 ? s.width / s.height : 1.5
                let w = min(max(h * aspect, h * 0.75), h * 2.2, area.width - WindowCard.chrome.width)
                return CGSize(width: w + WindowCard.chrome.width, height: h + WindowCard.chrome.height)
            }
            var rows: [[Int]] = [[]]
            var rowWidth: CGFloat = 0
            for (i, c) in cardSizes.enumerated() {
                if !rows[rows.count - 1].isEmpty && rowWidth + gap + c.width > area.width {
                    rows.append([])
                    rowWidth = 0
                }
                rowWidth += (rows[rows.count - 1].isEmpty ? 0 : gap) + c.width
                rows[rows.count - 1].append(i)
            }
            let rowHeight = h + WindowCard.chrome.height
            let total = CGFloat(rows.count) * rowHeight + CGFloat(rows.count - 1) * gap
            guard total <= area.height || h <= 60 else { continue }

            // At the smallest size, whatever still doesn't fit is left out (zero frame).
            var frames = [CGRect](repeating: .zero, count: sizes.count)
            var y = min(area.midY + total / 2, area.maxY)
            for row in rows {
                y -= rowHeight
                if y < area.minY - 1 { break }
                let width = row.reduce(0) { $0 + cardSizes[$1].width } + gap * CGFloat(row.count - 1)
                var x = area.midX - width / 2
                for i in row {
                    frames[i] = CGRect(x: x, y: y, width: cardSizes[i].width, height: rowHeight)
                    x += cardSizes[i].width + gap
                }
                y -= gap
            }
            return frames
        }
        return []
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func keyDown(with event: NSEvent) {
        guard !cards.isEmpty else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: onCancel?() // Esc
        case 123, 126: selected = ((selected ?? 0) - 1 + cards.count) % cards.count // ← ↑
        case 124, 125, 48: selected = selected.map { ($0 + 1) % cards.count } ?? 0 // → ↓ ⇥
        case 36, 76: if let selected { cards[selected].onPick?() } // ↩ ⌤
        default: super.keyDown(with: event)
        }
    }

    func present() {
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    func fadeOut() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            animator().alphaValue = 0
        }, completionHandler: { [self] in orderOut(nil) })
    }
}

/// Lightly tinted glass behind the cards; clicking it cancels.
private final class AssistBackdrop: NSVisualEffectView {
    var onClick: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        material = .fullScreenUI
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.borderWidth = 1

        let tint = NSView(frame: bounds)
        tint.autoresizingMask = [.width, .height]
        tint.wantsLayer = true
        tint.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
        addSubview(tint)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        super.updateLayer()
        layer?.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

private final class WindowCard: NSView {
    /// Space around the thumbnail: padding plus the icon/title header.
    static let chrome = CGSize(width: 16, height: 38)

    var onPick: (() -> Void)?
    var onHover: (() -> Void)?
    var isSelected = false { didSet { needsDisplay = true } }
    var thumbnailSize: CGSize { thumbView.frame.size }

    private let thumbView = NSImageView()
    private let placeholder = NSImageView()

    init(_ c: SnapAssist.Candidate, frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -3)

        let pad: CGFloat = 8
        let headerY = bounds.height - pad - 18
        let icon = NSImageView(frame: CGRect(x: pad, y: headerY, width: 18, height: 18))
        icon.image = c.icon
        icon.imageScaling = .scaleProportionallyUpOrDown
        let label = NSTextField(labelWithString: c.title)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.frame = CGRect(x: pad + 24, y: headerY + 1, width: bounds.width - 2 * pad - 24, height: 16)

        let thumbFrame = CGRect(x: pad, y: pad, width: bounds.width - 2 * pad, height: bounds.height - Self.chrome.height)
        thumbView.frame = thumbFrame
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.wantsLayer = true
        thumbView.layer?.cornerRadius = 6
        thumbView.layer?.masksToBounds = true
        thumbView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.05).cgColor

        // App icon stands in until the thumbnail arrives (or if capture isn't allowed).
        let side = min(64, thumbFrame.width, thumbFrame.height)
        placeholder.frame = CGRect(x: thumbFrame.midX - side / 2, y: thumbFrame.midY - side / 2, width: side, height: side)
        placeholder.image = c.icon
        placeholder.imageScaling = .scaleProportionallyUpOrDown

        [icon, label, thumbView, placeholder].forEach(addSubview)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func setThumbnail(_ image: CGImage) {
        #if HERO_SHOT
        let image = HeroShot.blurred(image)
        #endif
        thumbView.image = NSImage(cgImage: image, size: .zero)
        placeholder.isHidden = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderWidth = isSelected ? 3 : 0.5
        layer?.borderColor = (isSelected ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
    }

    override func mouseEntered(with event: NSEvent) { onHover?() }
    override func mouseExited(with event: NSEvent) { isSelected = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPick?() }
    }
}

/// Window snapshots via ScreenCaptureKit. Needs Screen Recording permission (asked for by the
/// setup window); without it, or with previews turned off, the cards keep showing app icons.
enum Thumbnailer {
    static let enabledKey = "showThumbnails"

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    static func requestPermission() {
        CGRequestScreenCaptureAccess()
        // On macOS 15 the call above doesn't always add the app to the Screen Recording list; a ScreenCaptureKit query does.
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { _, _ in }
    }

    static func capture(_ sizes: [CGWindowID: CGSize], completion: @escaping (CGWindowID, CGImage) -> Void) {
        guard UserDefaults.standard.bool(forKey: enabledKey), hasPermission else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
            for w in content?.windows ?? [] {
                guard let size = sizes[w.windowID], w.frame.width > 0, w.frame.height > 0 else { continue }
                let fit = min(size.width / w.frame.width, size.height / w.frame.height, 1) * scale
                let config = SCStreamConfiguration()
                config.width = max(1, Int(w.frame.width * fit))
                config.height = max(1, Int(w.frame.height * fit))
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                let id = w.windowID
                SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w),
                                                 configuration: config) { image, _ in
                    guard let image else { return }
                    DispatchQueue.main.async { completion(id, image) }
                }
            }
        }
    }
}
