import Foundation
import Observation

/// Everything the panel shows, and every action it offers.
@MainActor
@Observable
final class PortStore {
    enum Phase: Equatable { case loading, ready, failed }
    enum StopState: Equatable { case asking, stopping, stuck }
    enum Page { case ports, settings }
    enum Key { case up, down, left, right, enter, escape, stop }

    /// Things only the app around the store can do.
    enum Effect: Equatable {
        case open(URL)
        case reveal(String)
        case copy(String)
        case close
    }

    private(set) var phase = Phase.loading
    private(set) var processes: [PortProcess] = []
    private(set) var includesOtherUsers = false
    private(set) var stops: [PortProcess.ID: StopState] = [:]
    private(set) var arrivals: Set<PortProcess.ID> = []
    private(set) var expanded: Set<PortProcess.ID> = []
    private(set) var collapsed: Set<PortProcess.Kind> = [.system]
    private(set) var isConfirmingStopAll = false
    private(set) var message: String?
    /// Set when the keyboard moves the selection, so the list can scroll to it.
    private(set) var scrollTarget: PortProcess.ID?
    private(set) var isOpen = false
    var page = Page.ports
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            selection = nil
            cancelQuestions()
        }
    }

    private var selection: PortProcess.ID?
    /// A scan that began before a process ended would bring its row back for a moment.
    @ObservationIgnored private var stopped: Set<PortProcess.ID> = []
    @ObservationIgnored private let system: any PortSystem
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let stopTimeout: Duration
    @ObservationIgnored private var refreshLoop: Task<Void, Never>?
    @ObservationIgnored private var messageTimer: Task<Void, Never>?
    @ObservationIgnored var perform: (Effect) -> Void = { _ in }
    @ObservationIgnored var announce: (String) -> Void = { _ in }

    init(system: any PortSystem, settings: AppSettings, stopTimeout: Duration = .seconds(3)) {
        self.system = system
        self.settings = settings
        self.stopTimeout = stopTimeout
    }

    // MARK: Refreshing

    func setOpen(_ open: Bool) {
        isOpen = open
        if open {
            page = .ports
        } else {
            query = ""
            selection = nil
            scrollTarget = nil
            expanded = []
            cancelQuestions()
        }
        startRefreshing()
    }

    func startRefreshing() {
        refreshLoop?.cancel()
        refreshLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let wait: Duration = self.isOpen ? .seconds(2) : .seconds(5)
                try? await Task.sleep(for: wait, tolerance: wait / 4)
            }
        }
    }

    func refresh() async {
        let everyone = isOpen || settings.menuBarCount == .all
        do {
            let scan = try await system.scan(includingOtherUsers: everyone)
            guard !Task.isCancelled else { return }
            apply(scan)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }

    private func apply(_ scan: Scan) {
        var next = Self.sorted(scan.processes.filter { !stopped.contains($0.id) })
        Self.markOlderCopies(&next)
        let known = Set(processes.map(\.id)), current = Set(next.map(\.id))
        if phase == .ready, isOpen {
            arrivals = current.subtracting(known).filter { !$0.hasPrefix("other-") }
        } else {
            arrivals = []
        }
        // Without this, a new first row would take the highlight, and Stop would end the wrong process.
        if isOpen, selection == nil { selection = selected?.id }
        // Skipping equal values keeps SwiftUI from redrawing a list that did not change.
        if next != processes { processes = next }
        if includesOtherUsers != scan.includesOtherUsers { includesOtherUsers = scan.includesOtherUsers }
        if phase != .ready { phase = .ready }
        stops = stops.filter { current.contains($0.key) || $0.value == .stopping }
        expanded.formIntersection(current)
    }

    /// Lowest port first, with every server of one project kept together.
    static func sorted(_ processes: [PortProcess]) -> [PortProcess] {
        func group(_ process: PortProcess) -> String { process.kind == .project ? process.name : process.id }
        let first = Dictionary(processes.map { (group($0), $0.ports.first ?? 0) }, uniquingKeysWith: min)
        return processes.sorted {
            let left = (first[group($0)] ?? 0, group($0), $0.ports.first ?? 0)
            let right = (first[group($1)] ?? 0, group($1), $1.ports.first ?? 0)
            return left < right
        }
    }

    /// Two servers with the same name are often one that was forgotten. Point at the older one.
    static func markOlderCopies(_ processes: inout [PortProcess]) {
        let projects = processes.indices.filter { processes[$0].kind == .project }
        for indices in Dictionary(grouping: projects, by: { [processes[$0].name, processes[$0].detail] }).values {
            func start(_ index: Int) -> UInt64 { processes[index].identity?.startSeconds ?? 0 }
            guard indices.count > 1, let newest = indices.max(by: { start($0) < start($1) }) else { continue }
            for index in indices where start(index) < start(newest) {
                processes[index].detail += ", older copy"
            }
        }
    }

    // MARK: What is on screen

    var search: String { query.trimmingCharacters(in: .whitespaces) }

    /// The port being searched for, accepting both "3000" and ":3000".
    var searchedPort: String? {
        let digits = search.hasPrefix(":") ? String(search.dropFirst()) : search
        return !digits.isEmpty && digits.allSatisfy { ("0"..."9").contains($0) } ? digits : nil
    }

    var visible: [PortProcess] {
        guard search.isEmpty else { return matches }
        return PortProcess.Kind.allCases.filter { !collapsed.contains($0) }.flatMap(processes(of:))
    }

    func processes(of kind: PortProcess.Kind) -> [PortProcess] { processes.filter { $0.kind == kind } }

    private var matches: [PortProcess] {
        processes.map { (score($0), $0) }
            .filter { $0.0 > 0 }
            .sorted { ($1.0, $0.1.ports.first ?? 0) < ($0.0, $1.1.ports.first ?? 0) }
            .map(\.1)
    }

    private func score(_ process: PortProcess) -> Int {
        if let port = searchedPort {
            if process.ports.contains(where: { String($0) == port }) { return 4 }
            if process.ports.contains(where: { String($0).hasPrefix(port) }) { return 3 }
            return process.pid.map(String.init) == port ? 2 : 0
        }
        if process.name.localizedStandardContains(search) { return 3 }
        return "\(process.detail) \(process.command)".localizedStandardContains(search) ? 1 : 0
    }

    var selected: PortProcess? {
        guard phase == .ready else { return nil }
        let visible = visible
        return visible.first { $0.id == selection } ?? visible.first
    }

    /// The port a row leads with: the one searched for, or else the lowest.
    func mainPort(of process: PortProcess) -> Int {
        if let port = searchedPort {
            if let exact = process.ports.first(where: { String($0) == port }) { return exact }
            if let match = process.ports.first(where: { String($0).hasPrefix(port) }) { return match }
        }
        return process.ports.first ?? 0
    }

    var menuBarCount: Int? {
        guard phase == .ready else { return nil }
        let count = switch settings.menuBarCount {
        case .projects: processes(of: .project).count
        case .all: Set(processes.flatMap(\.ports)).count
        case .off: 0
        }
        return count == 0 ? nil : count
    }

    // MARK: Moving around

    func select(_ process: PortProcess) {
        guard selection != process.id else { return }
        if let selection, stops[selection] == .asking { stops[selection] = nil }
        selection = process.id
    }

    func toggleDetails(_ process: PortProcess) {
        if expanded.remove(process.id) == nil { expanded.insert(process.id) }
    }

    func toggle(_ kind: PortProcess.Kind) {
        if collapsed.remove(kind) == nil { collapsed.insert(kind) }
    }

    /// Returns false for keys the text field should handle itself.
    func handle(_ key: Key) -> Bool {
        if key == .escape { goBack(); return true }
        guard page == .ports, let selected else { return false }
        switch key {
        case .up, .down:
            let rows = visible
            guard let index = rows.firstIndex(of: selected) else { return true }
            // Until something is chosen, the first row is only a suggestion. Down moves past it.
            let next = rows[min(max(index + (key == .down ? 1 : -1), 0), rows.count - 1)]
            select(next)
            scrollTarget = next.id
        case .right:
            guard stops[selected.id] == nil, !expanded.contains(selected.id) else { return false }
            toggleDetails(selected)
        case .left:
            guard expanded.contains(selected.id) else { return false }
            toggleDetails(selected)
        case .enter:
            switch stops[selected.id] {
            case .asking: confirmStop(selected)
            case .stopping: break
            case .stuck, nil: selected.opensInBrowser ? open(selected) : toggleDetails(selected)
            }
        case .stop: stop(selected)
        case .escape: break
        }
        return true
    }

    private func goBack() {
        if page == .settings {
            page = .ports
        } else if isConfirmingStopAll || stops.values.contains(.asking) {
            cancelQuestions()
        } else if !query.isEmpty {
            query = ""
        } else {
            perform(.close)
        }
    }

    func cancelQuestions() {
        isConfirmingStopAll = false
        stops = stops.filter { $0.value != .asking }
    }

    // MARK: Stopping

    func stop(_ process: PortProcess) {
        guard process.lock == nil else { return }
        switch stops[process.id] {
        case .stopping: return
        case .stuck: begin(process, force: true)
        case .asking, nil:
            guard settings.asksBeforeStopping, process.needsConfirmation else { return begin(process, force: false) }
            select(process)
            expanded.remove(process.id)
            stops[process.id] = .asking
        }
    }

    func confirmStop(_ process: PortProcess) {
        guard stops[process.id] == .asking else { return }
        begin(process, force: false)
    }

    func askToStopAll() {
        cancelQuestions()
        isConfirmingStopAll = true
    }

    func stopAllProjects() {
        isConfirmingStopAll = false
        for process in processes(of: .project) where process.lock == nil && stops[process.id] != .stopping {
            begin(process, force: false)
        }
    }

    private func begin(_ process: PortProcess, force: Bool) {
        expanded.remove(process.id)
        stops[process.id] = .stopping
        Task { await finishStopping(process, force: force) }
    }

    private func finishStopping(_ process: PortProcess, force: Bool) async {
        do {
            try await system.stop(process, force: force)
        } catch {
            stops[process.id] = nil
            say("\(process.name): \(error.localizedDescription)")
            return
        }
        let deadline = ContinuousClock.now + stopTimeout
        while await system.isRunning(process) {
            guard ContinuousClock.now < deadline else {
                stops[process.id] = .stuck
                return
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
        remove(process)
        do {
            let held = try await portsStillHeld(from: process.ports)
            let ports = held.isEmpty ? process.ports : held
            let verb = ports.count == 1 ? "is" : "are"
            say("Stopped \(process.name). \(Format.fewPorts(ports, many: "ports")) \(verb) \(held.isEmpty ? "free" : "still in use")")
        } catch {
            // The process is gone, but whether its ports are free is unknown.
            say("Stopped \(process.name)")
        }
    }

    /// Workers can outlive the server that started them and keep its port. Give them a moment to end.
    private func portsStillHeld(from ports: [Int]) async throws -> [Int] {
        var held: [Int] = []
        for attempt in 0..<5 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(100)) }
            let inUse = Set(try await system.scan(includingOtherUsers: false).processes.flatMap(\.ports))
            held = ports.filter(inUse.contains)
            if held.isEmpty { break }
        }
        return held
    }

    private func remove(_ process: PortProcess) {
        if selected?.id == process.id {
            let rows = visible
            if let index = rows.firstIndex(where: { $0.id == process.id }) {
                selection = rows[(index + 1)...].first?.id ?? rows[..<index].last?.id
            }
        }
        stopped.insert(process.id)
        processes.removeAll { $0.id == process.id }
        stops[process.id] = nil
    }

    // MARK: Other actions

    func open(_ process: PortProcess) {
        guard let url = URL(string: "http://localhost:\(mainPort(of: process))") else { return }
        perform(.open(url))
        perform(.close)
    }

    func reveal(_ process: PortProcess) {
        guard let folder = process.folder else { return }
        perform(.reveal(folder))
        perform(.close)
    }

    func openAirPlaySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension") else { return }
        perform(.open(url))
        perform(.close)
    }

    func copy(_ text: String, message: String) {
        perform(.copy(text))
        say(message)
    }

    func say(_ text: String) {
        message = text
        announce(text)
        messageTimer?.cancel()
        messageTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}
