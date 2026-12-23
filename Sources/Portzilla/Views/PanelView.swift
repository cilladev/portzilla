import SwiftUI

struct PanelView: View {
    static let width: CGFloat = 408
    let store: PortStore
    let settings: AppSettings
    let loginItem: LoginItem
    let hasShortcut: Bool

    var body: some View {
        Group {
            switch store.page {
            case .ports: PortsPage(store: store)
            case .settings: SettingsPage(store: store, settings: settings, loginItem: loginItem, hasShortcut: hasShortcut)
            }
        }
        .frame(width: Self.width)
        .background(Theme.tint.opacity(0.55))
    }
}

private struct PortsPage: View {
    @Bindable var store: PortStore
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .accessibilityHidden(true)
                TextField("Find a port or project", text: $store.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($isSearching)
                Button("Settings", systemImage: "slider.horizontal.3") { store.page = .settings }
                    .labelStyle(.iconOnly)
                    .buttonStyle(IconButton())
                    .help("Settings")
            }
            .padding(.leading, 18)
            .padding(.trailing, 10)
            .frame(height: 54)

            Theme.line.frame(height: 1)
            PortList(store: store).frame(height: 456)
            Theme.line.frame(height: 1)
            Footer(store: store)
        }
        .onAppear { isSearching = true }
        .onChange(of: store.isOpen) { isSearching = store.isOpen }
    }
}

private struct Footer: View {
    let store: PortStore

    var body: some View {
        HStack(spacing: 12) {
            Text(store.message ?? "").lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if let process = store.selected {
                switch store.stops[process.id] {
                case .stopping: EmptyView()
                case .asking:
                    hint("Cancel", "esc")
                    hint("Stop", "↵")
                case let state:
                    hint(process.opensInBrowser ? "Open" : "Details", "↵")
                    if process.lock == nil { hint(state == .stuck ? "Force stop" : "Stop", "⌘⌫") }
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.secondary)
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .frame(height: 40)
    }

    private func hint(_ title: String, _ key: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
            KeyCap(symbol: key)
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}
