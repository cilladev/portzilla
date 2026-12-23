import AppKit
import SwiftUI

/// The window under the menu bar icon. It takes the keyboard without making the app in front inactive.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private static let cornerRadius: CGFloat = 20
    private let store: PortStore
    private let panel: KeyPanel
    private let hosting: NSHostingView<PanelView>
    private weak var anchor: NSStatusBarButton?
    private var keyMonitor: Any?
    private var lastClosed = Date.distantPast
    /// Keeps the panel open while another app is in front, for taking screenshots.
    var staysOpen = false

    init(store: PortStore, view: PanelView, anchor: NSStatusBarButton?) {
        self.store = store
        self.anchor = anchor
        hosting = NSHostingView(rootView: view)
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.mask(radius: Self.cornerRadius)
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])

        panel.contentView = background
        panel.delegate = self
        panel.title = "Portzilla"
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .utilityWindow
        followPage()
    }

    #if DEBUG
    /// The panel's content without the blur behind it, which only the window server can draw.
    func snapshot() -> Data? {
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }
    #endif

    func toggle() {
        if panel.isVisible { return close() }
        // Clicking the icon first takes the keyboard away, which already closed the panel.
        guard Date.now.timeIntervalSince(lastClosed) > 0.2 else { return }
        open()
    }

    func open() {
        store.setOpen(true)
        layout()
        panel.makeKeyAndOrderFront(nil)
        anchor?.highlight(true)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handles(event) == true } ? nil : event
            }
        }
    }

    func close() {
        guard panel.isVisible else { return }
        lastClosed = .now
        panel.orderOut(nil)
        anchor?.highlight(false)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        store.setOpen(false)
    }

    func windowDidResignKey(_ notification: Notification) {
        if !staysOpen { close() }
    }

    // MARK: Keyboard

    private func handles(_ event: NSEvent) -> Bool {
        guard event.window === panel else { return false }
        let editor = panel.firstResponder as? NSTextView
        // An input method is composing text and needs these keys.
        if editor?.hasMarkedText() == true { return false }
        let command = event.modifierFlags.contains(.command)
        switch event.specialKey {
        case .upArrow: return store.handle(.up)
        case .downArrow: return store.handle(.down)
        case .rightArrow:
            guard let editor, editor.isEditable, editor.selectedRange().location == editor.string.utf16.count else { return false }
            return store.handle(.right)
        case .leftArrow: return editor?.isEditable == true && store.handle(.left)
        case .carriageReturn, .enter:
            // With a button focused, Return belongs to that button.
            return editor?.isEditable == true && store.handle(.enter)
        case .delete where command: return store.handle(.stop)
        default: return event.keyCode == 53 && store.handle(.escape)
        }
    }

    // MARK: Position

    private func followPage() {
        withObservationTracking { _ = store.page } onChange: { [weak self] in
            Task { @MainActor in
                self?.layout()
                self?.followPage()
            }
        }
    }

    private func layout() {
        hosting.layoutSubtreeIfNeeded()
        let size = NSSize(width: PanelView.width, height: hosting.fittingSize.height)
        guard let button = anchor, let window = button.window, let screen = window.screen ?? .main else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let area = screen.visibleFrame
        let x = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        let top = min(icon.minY, area.maxY) - 6
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
