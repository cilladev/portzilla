import Foundation
import Testing
@testable import Portzilla

private actor FakeSystem: PortSystem {
    var processes: [PortProcess]
    var ignoresStop: Bool
    var failure: StopError?
    var forced: [String] = []
    let leavesBehind: PortProcess?

    init(_ processes: [PortProcess], ignoresStop: Bool = false, failure: StopError? = nil, leavesBehind: PortProcess? = nil) {
        self.leavesBehind = leavesBehind
        self.processes = processes
        self.ignoresStop = ignoresStop
        self.failure = failure
    }

    func scan(includingOtherUsers: Bool) -> Scan { Scan(processes: processes, includesOtherUsers: includingOtherUsers) }
    func isRunning(_ process: PortProcess) -> Bool { processes.contains { $0.id == process.id } }
    func stop(_ process: PortProcess, force: Bool) throws {
        if let failure { throw failure }
        if force { forced.append(process.id) } else if ignoresStop { return }
        processes.removeAll { $0.id == process.id }
        if let leavesBehind { processes.append(leavesBehind) }
    }
    func start(_ process: PortProcess) { processes.append(process) }
}

@MainActor
struct PortStoreTests {
    private func process(_ port: Int, _ name: String = "shop", kind: PortProcess.Kind = .project, also: [Int] = [],
                         start: UInt64 = 1, database: Bool = false, lock: PortProcess.Lock? = nil, id: String? = nil) -> PortProcess {
        PortProcess(id: id ?? "\(port)", identity: ProcessIdentity(pid: Int32(port), startSeconds: start, startMicroseconds: 0),
                    kind: kind, ports: [port] + also, name: name, detail: "Vite", lock: lock, isDatabase: database,
                    opensInBrowser: kind == .project)
    }

    private func store(_ system: FakeSystem) async throws -> PortStore {
        let defaults = try #require(UserDefaults(suiteName: "portzilla-tests-\(UUID().uuidString)"))
        let store = PortStore(system: system, settings: AppSettings(defaults: defaults), stopTimeout: .milliseconds(150))
        await store.refresh()
        return store
    }

    /// A row that appears just before the person presses Stop must not take the place of the one they see.
    @Test func `a new server at the top does not move the selection`() async throws {
        let system = FakeSystem([process(4000, "b")])
        let store = try await store(system)
        store.setOpen(true)
        try await wait { store.includesOtherUsers }
        await system.start(process(3000, "a"))
        await store.refresh()
        #expect(store.visible.first?.name == "a")
        #expect(store.selected?.name == "b")
        store.setOpen(false)
    }

    @Test func `a port that workers still hold is not called free`() async throws {
        let system = FakeSystem([process(8000, "api")], leavesBehind: process(8000, "worker", start: 2, id: "worker"))
        let store = try await store(system)
        store.stop(store.processes[0])
        try await wait { store.message != nil }
        #expect(store.message == "Stopped api. 8000 is still in use")
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    @Test func `an exact port comes first and leads the row`() async throws {
        let store = try await store(FakeSystem([process(3000), process(54321, "docker", kind: .tool, also: [5432]), process(54320)]))
        store.query = ":5432"
        #expect(store.selected?.name == "docker")
        #expect(store.visible.count == 2)
        #expect(store.selected.map(store.mainPort) == 5432)
    }

    @Test func `a project's servers stay together and the older twin is marked`() {
        var sorted = PortStore.sorted([process(5000, "b"), process(9000, "a", start: 5), process(3000, "a", start: 9)])
        #expect(sorted.map { $0.ports[0] } == [3000, 9000, 5000])
        PortStore.markOlderCopies(&sorted)
        #expect(sorted.map(\.detail) == ["Vite", "Vite, older copy", "Vite"])
    }

    @Test func `stopping removes the row and moves to the next one`() async throws {
        let store = try await store(FakeSystem([process(3000, "a"), process(4000, "b"), process(5000, "c")]))
        #expect(store.handle(.down))
        #expect(store.handle(.stop))
        try await wait { store.processes.count == 2 }
        #expect(store.selected?.name == "c")
        #expect(store.message == "Stopped b. 4000 is free")
    }

    @Test func `databases and shared processes ask first`() async throws {
        let store = try await store(FakeSystem([process(5432, "pg", kind: .tool, database: true), process(8000, "api", also: [8001])]))
        for process in store.processes {
            store.stop(process)
            #expect(store.stops[process.id] == .asking)
            #expect(store.handle(.escape))
            #expect(store.stops.isEmpty)
        }
        #expect(store.processes.count == 2)
    }

    @Test func `a process that ignores the request is only killed after a second yes`() async throws {
        let system = FakeSystem([process(3000)], ignoresStop: true)
        let store = try await store(system)
        store.stop(store.processes[0])
        try await wait { store.stops["3000"] == .stuck }
        #expect(await system.forced.isEmpty)
        store.stop(store.processes[0])
        try await wait { store.processes.isEmpty }
        #expect(await system.forced == ["3000"])
    }

    @Test func `locked processes are never stopped`() async throws {
        let system = FakeSystem([process(5000, "AirPlay", kind: .system, lock: .airPlay)])
        let store = try await store(system)
        store.query = "5000"
        _ = store.handle(.stop)
        #expect(store.stops.isEmpty)
    }

    @Test func `stop all only touches projects`() async throws {
        let store = try await store(FakeSystem([process(3000, "a"), process(8000, "b", also: [8001]), process(5432, "pg", kind: .tool, database: true)]))
        store.askToStopAll()
        store.stopAllProjects()
        try await wait { store.processes.count == 1 }
        #expect(store.processes.first?.name == "pg")
    }

    @Test func `a refused stop says so and keeps the row`() async throws {
        let store = try await store(FakeSystem([process(3000)], failure: .notAllowed))
        store.stop(store.processes[0])
        try await wait { store.message != nil }
        #expect(store.message == "shop: macOS didn’t allow that")
        #expect(store.processes.count == 1)
        #expect(store.stops.isEmpty)
    }

    @Test func `the menu bar counts projects unless told otherwise`() async throws {
        let store = try await store(FakeSystem([process(3000), process(5432, "pg", kind: .tool)]))
        #expect(store.menuBarCount == 1)
    }

    @Test func `many ports are counted instead of listed`() {
        #expect(Format.fewPorts([1, 2, 3], many: "ports") == "1, 2, 3")
        #expect(Format.fewPorts([1, 2, 3, 4], many: "ports") == "4 ports")
    }

    @Test(arguments: [(0, "now"), (59, "59m"), (60, "1h"), (134, "2h 14m"), (1440, "1 day"), (4400, "3 days")])
    func `ages are short`(minutes: Int, expected: String) {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(Format.age(since: now.addingTimeInterval(TimeInterval(-minutes * 60)), now: now) == expected)
    }
}
