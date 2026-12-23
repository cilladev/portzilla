import Darwin
import Foundation
import os

struct Scan: Equatable, Sendable {
    var processes: [PortProcess]
    /// False when only the current user's ports could be read.
    var includesOtherUsers: Bool
}

/// The Mac as the app sees it. Tests and the demo supply their own.
protocol PortSystem: Sendable {
    func scan(includingOtherUsers: Bool) async throws -> Scan
    func isRunning(_ process: PortProcess) async -> Bool
    func stop(_ process: PortProcess, force: Bool) async throws
}

enum StopError: LocalizedError, Equatable {
    case notAllowed
    case failed(Int32)

    var errorDescription: String? {
        switch self {
        case .notAllowed: "macOS didn’t allow that"
        case .failed(let code): "Couldn’t stop it (error \(code))"
        }
    }
}

/// An actor so that reading processes never blocks the main thread.
actor LiveSystem: PortSystem {
    private let classifier = Classifier()
    private let log = Logger(subsystem: "com.palora.portzilla", category: "scan")

    func scan(includingOtherUsers: Bool) throws -> Scan {
        let mine = Self.foldWorkers(try ProcessTable.listeningProcesses()).map(classifier.classify)
        guard includingOtherUsers else {
            return Scan(processes: mine, includesOtherUsers: false)
        }
        do {
            let minePorts = Set(mine.flatMap(\.ports))
            let others = try Netstat.listeners().filter { !minePorts.contains($0.port) }
            return Scan(processes: mine + classifier.classify(others), includesOtherUsers: true)
        } catch {
            log.error("Reading other users' ports failed: \(error.localizedDescription, privacy: .public)")
            return Scan(processes: mine, includesOtherUsers: false)
        }
    }

    /// Servers such as Uvicorn hand their socket to worker processes, so parent and worker both hold
    /// the port. Show the parent, because stopping a worker only makes the parent start a new one.
    static func foldWorkers(_ processes: [RawProcess]) -> [RawProcess] {
        let byPID = Dictionary(processes.map { ($0.identity.pid, $0) }, uniquingKeysWith: { first, _ in first })
        return processes.filter { process in
            guard let parent = byPID[process.parentPID] else { return true }
            return !Set(process.ports).isSubset(of: parent.ports)
        }
    }

    func isRunning(_ process: PortProcess) -> Bool {
        guard let identity = process.identity else { return false }
        return ProcessTable.identity(of: identity.pid) == identity
    }

    func stop(_ process: PortProcess, force: Bool) throws {
        guard process.lock == nil, let identity = process.identity, identity.pid > 1 else { throw StopError.notAllowed }
        // The process may have ended and its PID may now belong to something else.
        guard ProcessTable.identity(of: identity.pid) == identity else { return }
        guard kill(identity.pid, force ? SIGKILL : SIGTERM) != 0 else { return }
        switch errno {
        case ESRCH: return
        case EPERM: throw StopError.notAllowed
        case let code: throw StopError.failed(code)
        }
    }
}
