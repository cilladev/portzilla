import AppKit
import SwiftUI

@main
@MainActor
enum PortzillaApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let loginItem = LoginItem()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var store = PortStore(system: makeSystem(), settings: settings)
    private var panel: PanelController?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set by "make install", so that one command both installs the app and opens it at login.
        if CommandLine.arguments.contains("--open-at-login") { loginItem.set(true) }

        hotKey = HotKey { [weak self] in self?.panel?.toggle() }
        let view = PanelView(store: store, settings: settings, loginItem: loginItem, hasShortcut: hotKey != nil)
        let panel = PanelController(store: store, view: view, anchor: statusItem.button)
        self.panel = panel

        store.perform = { [weak panel] effect in
            switch effect {
            case .open(let url): NSWorkspace.shared.open(url)
            case .reveal(let folder): NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder)])
            case .copy(let text):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            case .close: panel?.close()
            }
        }
        store.announce = { AccessibilityNotification.Announcement($0).post() }

        statusItem.button?.image = Self.menuBarIcon
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        statusItem.button?.setAccessibilityLabel("Portzilla")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: .leftMouseDown)
        followCount()
        store.startRefreshing()
        #if DEBUG
        Demo.prepare(store: store, panel: panel)
        #endif
    }

    private func makeSystem() -> any PortSystem {
        #if DEBUG
        if Demo.isOn { return Demo.System() }
        #endif
        return LiveSystem()
    }

    @objc private func togglePanel() { panel?.toggle() }

    private func followCount() {
        let count = withObservationTracking { store.menuBarCount } onChange: { [weak self] in
            Task { @MainActor in self?.followCount() }
        }
        statusItem.button?.title = count.map { " \($0)" } ?? ""
    }

    private static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 15), flipped: true) { rect in
            NSColor.black.setFill()
            NSBezierPath(cgPath: Fins().path(in: rect).cgPath).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
