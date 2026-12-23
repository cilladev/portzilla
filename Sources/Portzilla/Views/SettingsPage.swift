import AppKit
import SwiftUI

struct SettingsPage: View {
    let store: PortStore
    @Bindable var settings: AppSettings
    let loginItem: LoginItem
    let hasShortcut: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button("Back", systemImage: "chevron.left") { store.page = .ports }
                    .labelStyle(.iconOnly)
                    .buttonStyle(IconButton())
                Text("Settings").font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .frame(height: 54)
            .padding(.leading, -8)

            row("Open at login", loginDetail) {
                if loginItem.needsApproval {
                    Button("Allow") { loginItem.openSystemSettings() }.buttonStyle(FilledButton())
                }
                toggle("Open at login", Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
            }
            row("Shortcut", hasShortcut ? "Opens Portzilla from any app" : "Another app is using it") {
                ForEach(["⌃", "⌥", "P"], id: \.self) { KeyCap(symbol: $0) }
            }
            row("Number in the menu bar", nil) {
                Picker("Number in the menu bar", selection: $settings.menuBarCount) {
                    ForEach(AppSettings.MenuBarCount.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            row("Ask before stopping databases", "Also asks when one process holds several ports") {
                toggle("Ask before stopping databases", $settings.asksBeforeStopping)
            }
            row("Portzilla \(Self.version)", nil) {
                Button("Quit Portzilla") { NSApp.terminate(nil) }.buttonStyle(FilledButton())
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
        .onAppear { loginItem.refresh() }
    }

    private var loginDetail: String? {
        loginItem.problem ?? (loginItem.needsApproval ? "Waiting for you to allow it in System Settings" : nil)
    }

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden().tint(Theme.accent)
    }

    private func row(_ title: String, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        VStack(spacing: 0) {
            Theme.line.frame(height: 1)
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13))
                    if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.secondary) }
                }
                Spacer(minLength: 8)
                control()
            }
            .frame(minHeight: 54)
        }
    }
}
