import Darwin
import Foundation
import Testing
@testable import Portzilla

struct SystemTests {
    @Test func `netstat output is read with and without process names`() {
        let output = """
        Active Internet connections (including servers)
        tcp6       0      0  ::1.8021               *.*                    LISTEN                 0            0  131072  131072          launchd:1      00180 00000006 0000000000000745 00000000 00000800      1      0 000000
        tcp4       0      0  *.8080                 *.*                    LISTEN                 0            0  131072  131072      Code Helper:4242   00180 00000006 0000000000000745 00000000 00000800      1      0 000000
        tcp4       0      0  127.0.0.1.631          *.*                    LISTEN      131072 131072    594      0 00180 00000006
        tcp4       0      0  10.0.0.2.50950         1.2.3.4.443            ESTABLISHED            0         1540  131376  131376    App:1964   00102 0
        """
        #expect(Netstat.parse(output) == [
            Netstat.Listener(port: 8021, isLoopback: true, processName: "launchd", pid: 1),
            Netstat.Listener(port: 8080, isLoopback: false, processName: "Code Helper", pid: 4242),
            Netstat.Listener(port: 631, isLoopback: true),
        ])
    }

    @Test func `arguments stop before the environment`() {
        var buffer = withUnsafeBytes(of: Int32(2)) { Array($0) }
        buffer += Array("/bin/node\0\0\0node\0server.js\0SECRET=1\0".utf8)
        #expect(ProcessTable.parseArguments(buffer[...]) == ["node", "server.js"])
        #expect(ProcessTable.parseArguments([1, 0]) == [])
    }

    @Test func `a worker that shares its parent's port is folded into the parent`() {
        func raw(_ pid: Int32, parent: Int32, _ ports: [Int]) -> RawProcess {
            RawProcess(identity: ProcessIdentity(pid: pid, startSeconds: 1, startMicroseconds: 0), parentPID: parent, path: "", ports: ports)
        }
        let result = LiveSystem.foldWorkers([raw(10, parent: 1, [8000]), raw(11, parent: 10, [8000]), raw(12, parent: 10, [9000])])
        #expect(result.map(\.identity.pid) == [10, 12])
    }

    /// Starts a real server, finds it, stops it, and checks the port is gone.
    @Test func `a real server is found and stopped`() async throws {
        let server = Process()
        server.executableURL = URL(filePath: "/usr/bin/nc")
        let port = Int.random(in: 42000...48000)
        server.arguments = ["-l", "-k", "127.0.0.1", String(port)]
        try server.run()
        defer { if server.isRunning { kill(server.processIdentifier, SIGKILL) } }

        let system = LiveSystem()
        var found: PortProcess?
        for _ in 0..<50 where found == nil {
            try await Task.sleep(for: .milliseconds(50))
            found = try await system.scan(includingOtherUsers: true).processes.first { $0.ports.contains(port) }
        }
        let process = try #require(found)
        #expect(process.pid == server.processIdentifier)
        #expect(!process.isOnNetwork)

        // A process with the same PID but another start time is a stranger and must survive.
        var stranger = process
        stranger.identity = ProcessIdentity(pid: server.processIdentifier, startSeconds: 1, startMicroseconds: 0)
        try await system.stop(stranger, force: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await system.isRunning(process))

        try await system.stop(process, force: false)
        for _ in 0..<50 where await system.isRunning(process) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(await !system.isRunning(process))
        #expect(try await !system.scan(includingOtherUsers: true).processes.contains { $0.ports.contains(port) })
    }
}
