import Darwin
import Foundation

/// What macOS reports about one listening process, before Portzilla names it.
struct RawProcess: Equatable, Sendable {
    var identity: ProcessIdentity
    var parentPID: Int32 = 0
    var path: String
    var arguments: [String] = []
    var folder: String?
    var ports: [Int]
    var isOnNetwork = false
    var memory: UInt64?
}

/// Reads the current user's processes through libproc, without launching any program.
enum ProcessTable {
    struct ReadError: LocalizedError {
        var errorDescription: String? { "macOS didn’t return the list of processes." }
    }

    static func listeningProcesses() throws -> [RawProcess] {
        try allPIDs().compactMap { pid in
            let sockets = listeningSockets(of: pid)
            guard !sockets.isEmpty, let info = basicInfo(of: pid) else { return nil }
            return RawProcess(
                identity: identity(from: info),
                parentPID: Int32(bitPattern: info.pbi_ppid),
                path: path(of: pid),
                arguments: arguments(of: pid),
                folder: workingFolder(of: pid),
                ports: Set(sockets.map(\.port)).sorted(),
                isOnNetwork: sockets.contains { !$0.isLoopback },
                memory: memory(of: pid)
            )
        }
    }

    static func identity(of pid: Int32) -> ProcessIdentity? {
        basicInfo(of: pid).map(identity(from:))
    }

    private static func identity(from info: proc_bsdinfo) -> ProcessIdentity {
        ProcessIdentity(pid: Int32(bitPattern: info.pbi_pid), startSeconds: info.pbi_start_tvsec,
                        startMicroseconds: info.pbi_start_tvusec)
    }

    private static func allPIDs() throws -> [Int32] {
        // Processes can start between the two calls, so leave room for more than the first count.
        let capacity = Int(proc_listallpids(nil, 0)) + 128
        guard capacity > 128 else { throw ReadError() }
        var pids = [Int32](repeating: 0, count: capacity)
        let count = proc_listallpids(&pids, Int32(capacity * MemoryLayout<Int32>.stride))
        guard count > 0 else { throw ReadError() }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }

    private static func basicInfo(of pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    // MARK: Sockets

    private struct ListeningSocket {
        let port: Int
        let isLoopback: Bool
    }

    private static func listeningSockets(of pid: Int32) -> [ListeningSocket] {
        // Zero for processes that belong to another user.
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride)
        let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * stride))
        guard filled > 0 else { return [] }

        return files.prefix(Int(filled) / stride).compactMap { file in
            guard file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { return nil }
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP),
                  info.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { return nil }
            let local = info.psi.soi_proto.pri_tcp.tcpsi_ini
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: local.insi_lport)))
            return port == 0 ? nil : ListeningSocket(port: port, isLoopback: isLoopback(local))
        }
    }

    private static func isLoopback(_ socket: in_sockinfo) -> Bool {
        if Int32(socket.insi_vflag) & INI_IPV6 != 0 {
            return withUnsafeBytes(of: socket.insi_laddr.ina_6) { bytes in
                bytes.dropLast().allSatisfy { $0 == 0 } && bytes.last == 1
            }
        }
        return UInt32(bigEndian: socket.insi_laddr.ina_46.i46a_addr4.s_addr) >> 24 == 127
    }

    // MARK: Details

    private static func path(of pid: Int32) -> String {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : ""
    }

    private static func workingFolder(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    private static func memory(of pid: Int32) -> UInt64? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? usage.ri_phys_footprint : nil
    }

    private static func arguments(of pid: Int32) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return parseArguments(buffer.prefix(size))
    }

    /// The buffer holds an argument count, the executable's path, NUL padding, then the arguments.
    /// The environment follows and can hold secrets, so parsing stops at the count.
    static func parseArguments(_ buffer: ArraySlice<UInt8>) -> [String] {
        let countSize = MemoryLayout<Int32>.size
        guard buffer.count > countSize else { return [] }
        let count = buffer.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        guard count > 0 else { return [] }
        let rest = buffer.dropFirst(countSize).drop { $0 != 0 }.drop { $0 == 0 }
        return rest.split(separator: 0, maxSplits: count, omittingEmptySubsequences: false)
            .prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { !$0.isEmpty }
    }
}
