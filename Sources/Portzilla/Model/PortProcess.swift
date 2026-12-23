import Foundation

/// One process that is listening on one or more TCP ports.
struct PortProcess: Identifiable, Equatable, Sendable {
    enum Kind: CaseIterable, Sendable {
        case project, tool, system

        var title: String {
            switch self {
            case .project: "Projects"
            case .tool: "Databases and tools"
            case .system: "macOS and apps"
            }
        }
    }

    /// Why a process can't be stopped from Portzilla.
    enum Lock: Equatable, Sendable {
        case airPlay
        case macOS
        case otherUser
    }

    let id: String
    var identity: ProcessIdentity?
    var kind: Kind
    var ports: [Int]
    var name: String
    var detail: String
    var command = ""
    var folder: String?
    var isOnNetwork = false
    var memory: UInt64?
    var lock: Lock?
    var isDatabase = false
    var opensInBrowser = false

    var pid: Int32? { identity?.pid }
    var needsConfirmation: Bool { isDatabase || ports.count > 1 }

    /// The command that deals with a port owned by another user. launchd (PID 1) holds ports on
    /// behalf of other services and must never be killed, so for it the command only looks.
    func terminalCommand(for port: Int) -> String {
        if let pid, pid > 1 { return "sudo kill \(pid)" }
        return "sudo lsof -nP -iTCP:\(port) -sTCP:LISTEN"
    }
}

/// macOS reuses PIDs. The start time tells two processes with the same PID apart.
struct ProcessIdentity: Hashable, Sendable {
    let pid: Int32
    let startSeconds: UInt64
    let startMicroseconds: UInt64

    var startedAt: Date? {
        startSeconds == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(startSeconds))
    }
}
