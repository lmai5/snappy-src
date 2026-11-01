import AppKit
import Carbon

/// Shortcut editor. Created on demand and released when closed.
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    private var recorders: [ShortcutRecorder] = []
    private let pauseHotkeys: () -> Void
    private let applyHotkeys: () -> Void
    private let onClose: () -> Void

    init(pauseHotkeys: @escaping () -> Void, applyHotkeys: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.pauseHotkeys = pauseHotkeys
        self.applyHotkeys = applyHotkeys
        self.onClose = onClose
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Snappy Shortcuts"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildContent() {
        let grid = NSGridView()
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        for action in Action.allCases {
            let recorder = ShortcutRecorder(action)
            recorder.onBegin = { [weak self, weak recorder] in
                self?.recorders.filter { $0 !== recorder && $0.isRecording }.forEach { $0.end() }
                self?.pauseHotkeys()
            }
            recorder.onRecord = { [weak self] in self?.assign($0, to: action) }
            recorder.onEnd = { [weak self] in self?.applyHotkeys() }
            recorders.append(recorder)
            grid.addRow(with: [NSTextField(labelWithString: action.title), recorder])
        }
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

        let hint = NSTextField(labelWithString: "Click a shortcut, then press the new keys.\nEsc cancels, ⌫ removes the shortcut.")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(restoreDefaults))

        let stack = NSStackView(views: [grid, hint, reset])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        window?.contentView = stack
    }

    private func assign(_ shortcut: Shortcut?, to action: Action) {
        if let shortcut {
            // A key combo can only belong to one action.
            for other in Action.allCases where other != action {
                if let s = other.shortcut, s.sameKeys(as: shortcut) { other.shortcut = nil }
            }
        }
        action.shortcut = shortcut
        recorders.forEach { $0.refresh() }
    }

    @objc private func restoreDefaults() {
        recorders.filter(\.isRecording).forEach { $0.end() }
        Action.resetAll()
        recorders.forEach { $0.refresh() }
        applyHotkeys()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ note: Notification) {
        recorders.filter(\.isRecording).forEach { $0.end() }
        DispatchQueue.main.async(execute: onClose)
    }
}

/// Button that records the next key combo pressed while it's active.
final class ShortcutRecorder: NSButton {
    let item: Action
    var onBegin: (() -> Void)?
    var onRecord: ((Shortcut?) -> Void)?
    var onEnd: (() -> Void)?
    private var monitor: Any?

    var isRecording: Bool { monitor != nil }

    init(_ item: Action) {
        self.item = item
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(clicked)
        widthAnchor.constraint(equalToConstant: 150).isActive = true
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        title = isRecording ? "Type shortcut…" : (item.shortcut?.display ?? "None")
    }

    @objc private func clicked() {
        isRecording ? end() : begin()
    }

    private func begin() {
        onBegin?()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            self?.handle(e)
            return nil
        }
        refresh()
    }

    private func handle(_ e: NSEvent) {
        let plain = e.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty
        let code = Int(e.keyCode)
        if plain && code == kVK_Escape { return end() }
        if plain && (code == kVK_Delete || code == kVK_ForwardDelete) {
            onRecord?(nil)
            return end()
        }
        guard let shortcut = Shortcut(event: e) else { return NSSound.beep() }
        onRecord?(shortcut)
        end()
    }

    func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        refresh()
        onEnd?()
    }
}
