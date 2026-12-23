import SwiftUI

struct PortList: View {
    let store: PortStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch store.phase {
        case .loading:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            EmptyMessage(title: "Couldn’t read your ports", detail: "macOS didn’t answer. Nothing was stopped.") {
                Button("Try again") { store.startRefreshing() }.buttonStyle(FilledButton())
            }
        case .ready where store.visible.isEmpty && !store.search.isEmpty: noMatch
        case .ready where store.processes.isEmpty:
            EmptyMessage(title: "All quiet", detail: "No ports in use. Start a server and it shows up here.")
        case .ready: list
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if store.search.isEmpty {
                        ForEach(PortProcess.Kind.allCases, id: \.self) { kind in
                            let processes = store.processes(of: kind)
                            if !processes.isEmpty {
                                SectionHeader(store: store, kind: kind, count: processes.count)
                                if !store.collapsed.contains(kind) { rows(processes) }
                            }
                        }
                    } else {
                        rows(store.visible).padding(.top, 8)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
                .animation(reduceMotion ? nil : Theme.motion, value: store.processes.map(\.id))
                .animation(reduceMotion ? nil : Theme.motion, value: store.expanded)
            }
            .onChange(of: store.scrollTarget) { _, target in
                if let target { proxy.scrollTo(target) }
            }
        }
    }

    private func rows(_ processes: [PortProcess]) -> some View {
        ForEach(processes) { process in
            PortRow(store: store, process: process, isSelected: store.selected?.id == process.id)
                .id(process.id)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var noMatch: some View {
        if let digits = store.searchedPort {
            if let port = Int(digits), (1...65535).contains(port) {
                if store.includesOtherUsers {
                    EmptyMessage(title: "\(String(port)) is free", detail: "Nothing is using this port.")
                } else {
                    EmptyMessage(title: "No match for \(String(port))",
                                 detail: "None of your processes use it. Another user’s might.")
                }
            } else {
                EmptyMessage(title: "\(digits) isn’t a port", detail: "Ports go from 1 to 65535.")
            }
        } else {
            EmptyMessage(title: "Nothing called “\(store.search)”", detail: "Search by port, project, tool or command.")
        }
    }
}

private struct SectionHeader: View {
    let store: PortStore
    let kind: PortProcess.Kind
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            if kind == .project, store.isConfirmingStopAll {
                Text("Stop all \(count) projects?").foregroundStyle(.primary)
                Spacer()
                Button("Cancel") { store.cancelQuestions() }.buttonStyle(TextButton())
                Button("Stop all") { store.stopAllProjects() }.buttonStyle(FilledButton(isDestructive: true))
            } else {
                let isCollapsed = store.collapsed.contains(kind)
                Button { store.toggle(kind) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        Text(kind.title)
                        Text("\(count)").fontWeight(.regular).foregroundStyle(Theme.tertiary)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
                if kind == .project, count > 1 {
                    Button("Stop all") { store.askToStopAll() }.buttonStyle(TextButton(isDestructive: true))
                }
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Theme.secondary)
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 36)
    }
}

struct EmptyMessage<Action: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 4) {
            Fins().fill(Theme.tertiary).frame(width: 50, height: 42).padding(.bottom, 8)
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.secondary)
            action.padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .lineLimit(3)
        .padding(.horizontal, 44)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyMessage where Action == EmptyView {
    init(title: String, detail: String) {
        self.init(title: title, detail: detail) { EmptyView() }
    }
}
