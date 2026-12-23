import Foundation

/// Lists every listening port on the Mac, including the ones other users own.
/// libproc hides those from us, and macOS only shows them to its own tools.
enum Netstat {
    struct Listener: Equatable, Sendable {
        var port: Int
        var isLoopback: Bool
        var processName: String?
        var pid: Int32?
    }

    enum Failure: LocalizedError {
        case exited(Int32)
        var errorDescription: String? {
            switch self { case .exited(let code): "netstat stopped with code \(code)." }
        }
    }

    static func listeners() throws -> [Listener] {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: "/usr/sbin/netstat")
        process.arguments = ["-anv", "-p", "tcp"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.exited(process.terminationStatus) }
        return parse(String(decoding: data, as: UTF8.self))
    }

    static func parse(_ output: String) -> [Listener] {
        output.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("tcp"), let state = line.range(of: " LISTEN ") else { return nil }
            let columns = line[..<state.lowerBound].split(separator: " ")
            guard columns.count >= 5, let dot = columns[3].lastIndex(of: "."),
                  let port = Int(columns[3][columns[3].index(after: dot)...]) else { return nil }
            let address = columns[3][..<dot]
            var listener = Listener(port: port, isLoopback: address == "::1" || address.hasPrefix("127."))
            // Newer versions of macOS print "name:pid" after four counters. Names can hold spaces.
            if let match = line[state.upperBound...].firstMatch(of: /^\s*(?:\d+\s+){4}(\S.*?):(\d+)\s/) {
                listener.processName = String(match.1)
                listener.pid = Int32(match.2)
            }
            return listener
        }
    }
}
