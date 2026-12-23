import Foundation

/// Turns what macOS reports into a name a person recognises.
struct Classifier: Sendable {
    var home = NSHomeDirectory()
    var fileExists: @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }

    func classify(_ raw: RawProcess) -> PortProcess {
        let executable = raw.path.lastComponent
        var result = PortProcess(
            id: "\(raw.identity.pid)-\(raw.identity.startSeconds)-\(raw.identity.startMicroseconds)",
            identity: raw.identity, kind: .tool, ports: raw.ports,
            name: readableName(raw), detail: "Command line tool",
            command: raw.arguments.isEmpty ? raw.path : raw.arguments.joined(separator: " "),
            folder: raw.folder == "/" ? nil : raw.folder,
            isOnNetwork: raw.isOnNetwork, memory: raw.memory
        )

        if let system = systemService(raw, executable) {
            result.kind = .system
            (result.name, result.detail, result.lock) = system
        } else if let tool = Self.tools.first(where: { executable.lowercased().hasPrefix($0.executable) }) {
            (result.name, result.detail) = (tool.name, tool.detail)
            result.isDatabase = tool.isDatabase
            result.opensInBrowser = tool.opensInBrowser
        } else if let project = project(for: raw, executable) {
            result.kind = .project
            result.name = project.name
            result.detail = [framework(raw, executable), project.subfolder].compactMap(\.self).joined(separator: ", ")
            result.opensInBrowser = true
        } else if let runtime = Self.runtime(executable) {
            result.name = scriptName(raw) ?? runtime
            result.detail = runtime
            result.opensInBrowser = true
        } else if let app = appName(raw.path) {
            result.kind = .system
            (result.name, result.detail) = (app, "App")
        }
        return result
    }

    /// Ports that belong to another user, usually macOS itself.
    func classify(_ listeners: [Netstat.Listener]) -> [PortProcess] {
        Dictionary(grouping: listeners, by: \.port).map { port, group in
            let first = group.first { $0.pid != nil } ?? group[0]
            let known = Self.wellKnownPorts[port]
            return PortProcess(
                id: "other-\(port)",
                identity: first.pid.map { ProcessIdentity(pid: $0, startSeconds: 0, startMicroseconds: 0) },
                kind: .system, ports: [port],
                name: known ?? first.processName ?? "Another user",
                detail: "Owned by another user",
                command: first.processName ?? "",
                isOnNetwork: group.contains { !$0.isLoopback },
                lock: .otherUser
            )
        }
    }

    // MARK: macOS and apps

    private func systemService(_ raw: RawProcess, _ executable: String) -> (String, String, PortProcess.Lock?)? {
        guard ["/System/", "/usr/libexec/", "/usr/sbin/"].contains(where: raw.path.hasPrefix) else { return nil }
        // The system's own Python and Ruby run people's code, so treat those like any other runtime.
        guard Self.runtime(executable) == nil else { return nil }
        switch executable {
        case "ControlCenter" where !Set(raw.ports).isDisjoint(with: [5000, 7000]):
            return ("AirPlay Receiver", "macOS", .airPlay)
        case "rapportd": return ("Handoff", "macOS", .macOS)
        default: return (executable, "macOS", .macOS)
        }
    }

    private func appName(_ path: String) -> String? {
        path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    }

    private func readableName(_ raw: RawProcess) -> String {
        // Some tools name their binary after its version, such as versions/2.1.0.
        let candidates = [raw.path.lastComponent, raw.arguments.first?.lastComponent ?? ""]
        return candidates.first { $0.first?.isLetter == true } ?? "Process \(raw.identity.pid)"
    }

    // MARK: Projects

    private struct Project {
        let name: String
        let subfolder: String?
    }

    /// Only a language runtime, or a program built inside the project, counts as the project's server.
    /// Other tools that merely run in the folder, such as an assistant or an editor, do not,
    /// because "Stop all" must never end them.
    private func project(for raw: RawProcess, _ executable: String) -> Project? {
        guard let folder = raw.folder, canHoldProject(folder) else { return nil }
        let root = projectRoot(of: folder)
        let isBuiltHere = raw.path.hasPrefix(root + "/")
        guard isBuiltHere || Self.runtime(executable) != nil, !isAssistantHelper(raw) else { return nil }
        let subfolder = folder == root ? nil : String(folder.dropFirst(root.count + 1))
        return Project(name: root.lastComponent, subfolder: subfolder)
    }

    private func isAssistantHelper(_ raw: RawProcess) -> Bool {
        raw.arguments.contains { $0.lowercased().contains(/\bmcp\b/) }
    }

    private func canHoldProject(_ folder: String) -> Bool {
        if folder.hasPrefix(home + "/") {
            let top = folder.dropFirst(home.count + 1).prefix { $0 != "/" }
            return top != "Library" && !top.hasPrefix(".")
        }
        return folder.hasPrefix("/Volumes/") || folder.hasPrefix("/private/tmp/")
    }

    private func projectRoot(of folder: String) -> String {
        // Looking inside these folders makes macOS ask the person for permission.
        let isPrivate = ["Documents", "Desktop", "Downloads"].contains { folder.hasPrefix("\(home)/\($0)/") }
        if isPrivate { return folder }

        var nearestManifest: String?
        var current = folder
        while current != home, current.count > 1 {
            if fileExists(current + "/.git") { return current }
            if nearestManifest == nil, Self.manifests.contains(where: { fileExists("\(current)/\($0)") }) {
                nearestManifest = current
            }
            current = current.parentFolder
        }
        return nearestManifest ?? folder
    }

    private func framework(_ raw: RawProcess, _ executable: String) -> String {
        let words = raw.arguments.flatMap { $0.split(separator: " ") }.map { word in
            String(word).lastComponent.split(separator: ".").first.map(String.init)?.lowercased() ?? ""
        }
        for word in words {
            if let name = Self.frameworks[word] { return name }
        }
        return Self.runtime(executable) ?? executable
    }

    private func scriptName(_ raw: RawProcess) -> String? {
        raw.arguments.dropFirst().first { !$0.hasPrefix("-") }?.lastComponent
    }

    static func runtime(_ executable: String) -> String? {
        let name = executable.lowercased()
        if name.hasPrefix("python") { return "Python" }
        return ["node": "Node", "bun": "Bun", "deno": "Deno", "ruby": "Ruby", "php": "PHP", "java": "Java",
                "dotnet": ".NET", "beam.smp": "Elixir"][name]
    }

    // MARK: Known names

    private struct Tool {
        let executable, name, detail: String
        var isDatabase = false
        var opensInBrowser = false
    }

    private static let tools = [
        Tool(executable: "postgres", name: "Postgres", detail: "Database", isDatabase: true),
        Tool(executable: "redis-server", name: "Redis", detail: "Database", isDatabase: true),
        Tool(executable: "valkey-server", name: "Valkey", detail: "Database", isDatabase: true),
        Tool(executable: "mysqld", name: "MySQL", detail: "Database", isDatabase: true),
        Tool(executable: "mariadbd", name: "MariaDB", detail: "Database", isDatabase: true),
        Tool(executable: "mongod", name: "MongoDB", detail: "Database", isDatabase: true),
        Tool(executable: "clickhouse", name: "ClickHouse", detail: "Database", isDatabase: true),
        Tool(executable: "memcached", name: "Memcached", detail: "Cache", isDatabase: true),
        Tool(executable: "com.docker", name: "Docker", detail: "Containers", opensInBrowser: true),
        Tool(executable: "orbstack", name: "OrbStack", detail: "Containers", opensInBrowser: true),
        Tool(executable: "adb", name: "adb", detail: "Android Debug Bridge"),
        Tool(executable: "qemu-system", name: "Android Emulator", detail: "Virtual device"),
        Tool(executable: "ollama", name: "Ollama", detail: "Local models", opensInBrowser: true),
        Tool(executable: "nginx", name: "nginx", detail: "Web server", opensInBrowser: true),
        Tool(executable: "caddy", name: "Caddy", detail: "Web server", opensInBrowser: true),
    ]

    private static let frameworks = [
        "next": "Next.js", "next-server": "Next.js", "vite": "Vite", "storybook": "Storybook", "nuxt": "Nuxt",
        "nuxi": "Nuxt", "astro": "Astro", "remix": "Remix", "remix-serve": "Remix", "react-router": "React Router",
        "webpack": "webpack", "webpack-dev-server": "webpack", "react-scripts": "Create React App",
        "ng": "Angular", "gatsby": "Gatsby", "expo": "Expo", "metro": "Metro", "wrangler": "Wrangler",
        "workerd": "Workers runtime", "esbuild": "esbuild", "uvicorn": "Uvicorn", "fastapi": "FastAPI",
        "flask": "Flask", "gunicorn": "Gunicorn", "manage": "Django", "jupyter-lab": "Jupyter",
        "jupyter-notebook": "Jupyter", "rails": "Rails", "puma": "Puma", "artisan": "Laravel", "jekyll": "Jekyll",
    ]

    private static let manifests = [
        "package.json", "pyproject.toml", "requirements.txt", "Cargo.toml", "go.mod", "Gemfile", "composer.json",
        "pom.xml", "build.gradle", "mix.exs", "Package.swift",
    ]

    private static let wellKnownPorts = [
        22: "Remote Login", 88: "Kerberos", 445: "File Sharing", 548: "File Sharing", 631: "Printing",
        3283: "Remote Management", 5900: "Screen Sharing", 8021: "FTP Proxy",
    ]
}

private extension String {
    var lastComponent: String { split(separator: "/").last.map(String.init) ?? self }
    var parentFolder: String { (self as NSString).deletingLastPathComponent }
}
