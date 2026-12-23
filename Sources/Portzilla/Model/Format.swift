import Foundation

enum Format {
    static func age(since start: Date?, now: Date = .now) -> String {
        guard let start else { return "" }
        let minutes = Int(now.timeIntervalSince(start)) / 60
        switch minutes {
        case ..<1: return "now"
        case ..<60: return "\(minutes)m"
        case ..<1440:
            let rest = minutes % 60
            return rest == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(rest)m"
        default:
            let days = minutes / 1440
            return days == 1 ? "1 day" : "\(days) days"
        }
    }

    static func memory(_ bytes: UInt64) -> String {
        bytes.formatted(.byteCount(style: .memory))
    }

    static func folder(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func ports(_ ports: [Int]) -> String {
        ports.map(String.init).joined(separator: ", ")
    }

    /// For a sentence: names a few ports, and counts them when there are many.
    static func fewPorts(_ ports: [Int], many: String) -> String {
        ports.count > 3 ? "\(ports.count) \(many)" : self.ports(ports)
    }
}
