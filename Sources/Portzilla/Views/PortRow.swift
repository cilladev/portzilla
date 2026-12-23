import AppKit
import SwiftUI

struct PortRow: View {
    let store: PortStore
    let process: PortProcess
    let isSelected: Bool
    @State private var isNew = false

    private var state: PortStore.StopState? { store.stops[process.id] }
    private var isExpanded: Bool { store.expanded.contains(process.id) }

    var body: some View {
        VStack(spacing: 0) {
            if state == .asking {
                StopQuestion(store: store, process: process)
            } else {
                HStack(spacing: 2) {
                    summary
                    trailing
                }
                .padding(.trailing, 8)
                .frame(height: 50)
                if isExpanded { PortDetails(store: store, process: process).transition(.opacity) }
            }
        }
        .background(background, in: .rect(cornerRadius: 11))
        .contentShape(.rect)
        .onContinuousHover { phase in
            // Scrolling moves rows under a still pointer. Only a real movement should select.
            if case .active = phase, PointerMovement.happened() { store.select(process) }
        }
        .onAppear {
            guard store.arrivals.contains(process.id) else { return }
            isNew = true
            withAnimation(.easeOut(duration: 1.2).delay(0.5)) { isNew = false }
        }
    }

    private var background: Color {
        if state == .asking { return Theme.danger.opacity(0.12) }
        if isNew { return Theme.accent.opacity(0.22) }
        return isSelected ? Theme.selection : .clear
    }

    private var summary: some View {
        Button {
            store.select(process)
            store.toggleDetails(process)
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    port.font(.system(size: 15, weight: .semibold, design: .monospaced))
                    if process.ports.count > 1 {
                        Text("+\(process.ports.count - 1) more").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                    }
                }
                .frame(width: 74, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(process.name).font(.system(size: 13, weight: .medium))
                    Text(state == .stuck ? "Didn’t stop when asked" : process.detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.leading, 10)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Port \(Format.ports(process.ports)), \(process.name), \(process.detail)")
        .accessibilityHint(isExpanded ? "Hides details" : "Shows details")
    }

    private var port: Text {
        let digits = String(store.mainPort(of: process))
        guard let search = store.searchedPort, digits.hasPrefix(search) else { return Text(digits) }
        return Text(search).foregroundStyle(Theme.accent) + Text(digits.dropFirst(search.count))
    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .stopping:
            HStack(spacing: 7) {
                ProgressView().controlSize(.mini)
                Text("Stopping").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            .padding(.trailing, 6)
        case .stuck:
            Button("Force stop") { store.stop(process) }.buttonStyle(FilledButton(isDestructive: true))
        case .asking, nil:
            if isSelected {
                if process.opensInBrowser {
                    Button("Open") { store.open(process) }.buttonStyle(TextButton())
                }
                if process.lock == nil {
                    Button("Stop") { store.stop(process) }.buttonStyle(TextButton(isDestructive: true))
                } else {
                    Button("Why it’s locked") { store.toggleDetails(process) }.buttonStyle(TextButton())
                }
            } else {
                Text(Format.age(since: process.identity?.startedAt))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Theme.tertiary)
                    .padding(.trailing, 6)
            }
        }
    }
}

@MainActor
private enum PointerMovement {
    private static var last = NSEvent.mouseLocation

    static func happened() -> Bool {
        let now = NSEvent.mouseLocation
        defer { last = now }
        return now != last
    }
}

private struct StopQuestion: View {
    let store: PortStore
    let process: PortProcess

    private var consequence: String {
        if process.isDatabase { return "Apps connected to it will lose their connection." }
        let others = process.ports.filter { $0 != store.mainPort(of: process) }
        return "This also frees \(Format.fewPorts(others, many: "other ports"))."
    }

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Stop \(process.name)?").font(.system(size: 13, weight: .medium))
                Text(consequence).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Cancel") { store.cancelQuestions() }.buttonStyle(TextButton())
            Button("Stop") { store.confirmStop(process) }.buttonStyle(FilledButton(isDestructive: true))
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .frame(minHeight: 50)
    }
}

private struct PortDetails: View {
    let store: PortStore
    let process: PortProcess

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if process.ports.count > 1 { line("Ports", Format.ports(process.ports)) }
            if let folder = process.folder { line("Folder", Format.folder(folder)) }
            if !process.command.isEmpty { line("Command", process.command, isCode: true) }
            line("Open to", process.isOnNetwork ? "Devices on your network" : "This Mac only")
            if let memory = process.memory { line("Memory", Format.memory(memory)) }
            if let pid = process.pid { line("PID", String(pid)) }
            if let lock = process.lock { line("To free it", explanation(of: lock)) }
            HStack(spacing: 6) { actions }.padding(.leading, 74).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.top, 3)
        .padding(.bottom, 12)
    }

    private func line(_ title: String, _ value: String, isCode: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(title).foregroundStyle(Theme.tertiary).frame(width: 74, alignment: .leading)
            Text(value)
                .font(.system(size: isCode ? 11.5 : 12, design: isCode ? .monospaced : .default))
                .lineLimit(isCode ? 5 : 3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .help(isCode ? value : "")
        }
        .font(.system(size: 12))
    }

    private func explanation(of lock: PortProcess.Lock) -> String {
        switch lock {
        case .airPlay: "macOS restarts this if it is stopped. Turn off AirPlay Receiver in System Settings."
        case .macOS: "This is part of macOS, which starts it again if it is stopped."
        case .otherUser: "It belongs to another user, usually macOS itself. Use the command in Terminal."
        }
    }

    @ViewBuilder private var actions: some View {
        let port = store.mainPort(of: process)
        Group {
            if process.lock == .airPlay {
                Button("Open System Settings") { store.openAirPlaySettings() }
            } else if process.lock == .otherUser {
                Button("Copy command") { store.copy(process.terminalCommand(for: port), message: "Command copied") }
            }
            if process.opensInBrowser {
                Button("Copy address") { store.copy("http://localhost:\(port)", message: "Address copied") }
            }
            if process.kind == .project {
                Button("Show in Finder") { store.reveal(process) }
            }
            if let pid = process.pid, process.kind != .project {
                Button("Copy PID") { store.copy(String(pid), message: "PID copied") }
            }
        }
        .buttonStyle(FilledButton())
    }
}
