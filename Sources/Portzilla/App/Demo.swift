#if DEBUG
import AppKit

/// Sample data for screenshots and for trying the design. Release builds leave this out.
/// Options: --demo, --dark, --light, --settings, --query <text>, --expand <port>, --ask <port>, --snapshot <file>
@MainActor
enum Demo {
    nonisolated static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    static func prepare(store: PortStore, panel: PanelController) {
        guard isOn else { return }
        let arguments = CommandLine.arguments
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        panel.staysOpen = true
        Task {
            await store.refresh()
            try? await Task.sleep(for: .milliseconds(300))
            panel.open()
            if arguments.contains("--settings") { store.page = .settings }
            if let query = value("--query") { store.query = query }
            let expand = value("--expand").flatMap(Int.init), ask = value("--ask").flatMap(Int.init)
            if let expand, let process = store.processes.first(where: { $0.ports.contains(expand) }) { store.select(process); store.toggleDetails(process) }
            if let ask, let process = store.processes.first(where: { $0.ports.contains(ask) }) { store.stop(process) }
            if let file = value("--snapshot") {
                try? await Task.sleep(for: .milliseconds(700))
                do {
                    guard let image = panel.snapshot() else { throw CocoaError(.fileWriteUnknown) }
                    try image.write(to: URL(filePath: file))
                } catch {
                    print("Couldn't save the snapshot: \(error.localizedDescription)")
                }
                NSApp.terminate(nil)
            }
        }
    }

    actor System: PortSystem {
        private var processes = Demo.processes
        private var ignoringStop: Set<PortProcess.ID> = ["8788"]
        private var stopping: Set<PortProcess.ID> = []

        func scan(includingOtherUsers: Bool) -> Scan { Scan(processes: processes, includesOtherUsers: true) }
        func isRunning(_ process: PortProcess) -> Bool { processes.contains { $0.id == process.id } }

        func stop(_ process: PortProcess, force: Bool) async {
            if ignoringStop.contains(process.id), !force { return }
            try? await Task.sleep(for: .milliseconds(500))
            processes.removeAll { $0.id == process.id }
        }
    }

    nonisolated private static let processes: [PortProcess] = {
        func make(_ kind: PortProcess.Kind, _ ports: [Int], _ name: String, _ detail: String, minutes: Int,
                  _ command: String, folder: String? = nil, megabytes: UInt64, network: Bool = false,
                  lock: PortProcess.Lock? = nil, database: Bool = false, web: Bool = false) -> PortProcess {
            let start = UInt64(Date.now.timeIntervalSince1970) - UInt64(minutes * 60)
            let identity = ProcessIdentity(pid: Int32(40000 + ports[0] % 20000), startSeconds: start, startMicroseconds: 0)
            return PortProcess(id: String(ports[0]), identity: identity, kind: kind, ports: ports, name: name,
                               detail: detail, command: command, folder: folder.map { NSHomeDirectory() + $0 },
                               isOnNetwork: network, memory: megabytes << 20, lock: lock, isDatabase: database,
                               opensInBrowser: web || kind == .project)
        }
        let day = 1440
        return [
            make(.project, [3000], "storefront", "Next.js, web", minutes: 134, "node node_modules/.bin/next dev", folder: "/code/storefront/web", megabytes: 412),
            make(.project, [4000], "storefront", "Node, api", minutes: 134, "node --watch src/server.ts", folder: "/code/storefront/api", megabytes: 138),
            make(.project, [5173], "field-notes", "Vite", minutes: 38, "node node_modules/.bin/vite --host", folder: "/code/field-notes", megabytes: 196, network: true),
            make(.project, [5174], "field-notes", "Vite", minutes: 3 * day, "node node_modules/.bin/vite --host", folder: "/code/field-notes", megabytes: 201, network: true),
            make(.project, [6006], "tidepool-ui", "Storybook", minutes: 302, "node node_modules/.bin/storybook dev -p 6006", folder: "/code/tidepool-ui", megabytes: 530),
            make(.project, [8000, 8001], "atlas", "Uvicorn", minutes: 69, "python -m uvicorn atlas.main:app --reload", folder: "/code/atlas", megabytes: 94),
            make(.project, [8081], "pocket-guide", "Expo", minutes: 52, "node node_modules/.bin/expo start", folder: "/code/pocket-guide", megabytes: 688, network: true),
            make(.project, [8788], "mail-worker", "Wrangler", minutes: 6 * day, "node node_modules/.bin/wrangler dev", folder: "/code/mail-worker", megabytes: 77),
            make(.tool, [5432], "Postgres", "Database", minutes: 6 * day, "/opt/homebrew/opt/postgresql@17/bin/postgres", megabytes: 61, database: true),
            make(.tool, [6379], "Redis", "Database", minutes: 6 * day, "redis-server 127.0.0.1:6379", megabytes: 9, database: true),
            make(.tool, [54321, 54322, 54323], "Docker", "Containers", minutes: day, "com.docker.backend services", megabytes: 1900, web: true),
            make(.tool, [5037], "adb", "Android Debug Bridge", minutes: day, "adb -L tcp:5037 fork-server server", megabytes: 12),
            make(.tool, [11434], "Ollama", "Local models", minutes: 2 * day, "ollama serve", megabytes: 240, web: true),
            make(.system, [5000, 7000], "AirPlay Receiver", "macOS", minutes: 6 * day, "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", megabytes: 48, network: true, lock: .airPlay),
            make(.system, [57621], "Spotify", "App", minutes: 561, "/Applications/Spotify.app/Contents/MacOS/Spotify", megabytes: 280, network: true),
            make(.system, [22], "Remote Login", "Owned by another user", minutes: 6 * day, "launchd", megabytes: 3, network: true, lock: .otherUser),
        ]
    }()
}
#endif
