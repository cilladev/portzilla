import Testing
@testable import Portzilla

struct ClassifierTests {
    private func classify(
        _ path: String, _ arguments: [String] = [], folder: String? = nil, ports: [Int] = [3000], files: Set<String> = []
    ) -> PortProcess {
        Classifier(home: "/Users/me", fileExists: { files.contains($0) }).classify(RawProcess(
            identity: ProcessIdentity(pid: 100, startSeconds: 1, startMicroseconds: 0),
            path: path, arguments: arguments, folder: folder, ports: ports
        ))
    }

    @Test func `a server is named after its repository, with the framework and subfolder`() {
        let result = classify("/usr/local/bin/node", ["node", "node_modules/.bin/next", "dev"],
                              folder: "/Users/me/code/shop/web",
                              files: ["/Users/me/code/shop/.git", "/Users/me/code/shop/web/package.json"])
        #expect(result.kind == .project)
        #expect(result.name == "shop")
        #expect(result.detail == "Next.js, web")
        #expect(result.opensInBrowser)
    }

    @Test func `without a repository the nearest manifest is the project`() {
        let result = classify("/opt/homebrew/bin/python3.12", ["python", "app.py"], folder: "/Users/me/code/api/src",
                              files: ["/Users/me/code/api/pyproject.toml"])
        #expect(result.name == "api")
        #expect(result.detail == "Python, src")
    }

    @Test(arguments: [
        (["node", "/x/.bin/vite", "--host"], "Vite"),
        (["next-server (v15.1.0)"], "Next.js"),
        (["python", "-m", "uvicorn", "main:app"], "Uvicorn"),
        (["python", "manage.py", "runserver"], "Django"),
        (["node", "server.js"], "Node"),
        (["node", "/Users/me/nextcloud/run.js"], "Node"),
    ])
    func `frameworks are recognised from the command`(arguments: [String], expected: String) {
        #expect(classify("/usr/local/bin/node", arguments, folder: "/Users/me/code/a").detail == expected)
    }

    // "Stop all" ends every project, so these must never count as one.
    @Test func `an assistant or editor running in a project is not that project`() {
        let files: Set = ["/Users/me/code/shop/.git"]
        let assistant = classify("/Users/me/.local/share/claude/versions/2.1.0", ["claude"],
                                 folder: "/Users/me/code/shop", files: files)
        #expect(assistant.kind == .tool)
        #expect(assistant.name == "claude")
        let editor = classify("/Applications/Editor.app/Contents/Frameworks/Editor Helper.app/Contents/MacOS/Editor Helper",
                              folder: "/Users/me/code/shop", files: files)
        #expect(editor.kind == .system)
        #expect(editor.name == "Editor")
        let helper = classify("/usr/local/bin/node", ["node", "/x/context-mcp/index.js"], folder: "/Users/me/code/shop", files: files)
        #expect(helper.kind == .tool)
    }

    @Test func `a program built inside the project counts as the project`() {
        let result = classify("/Users/me/code/engine/target/debug/engine", ["target/debug/engine"],
                              folder: "/Users/me/code/engine", files: ["/Users/me/code/engine/Cargo.toml"])
        #expect(result.kind == .project)
        #expect(result.detail == "engine")
    }

    @Test func `private folders are never looked into`() {
        let classifier = Classifier(home: "/Users/me", fileExists: { path in
            Issue.record("Looked at \(path)")
            return false
        })
        let result = classifier.classify(RawProcess(
            identity: ProcessIdentity(pid: 1, startSeconds: 1, startMicroseconds: 0),
            path: "/usr/local/bin/node", folder: "/Users/me/Documents/site", ports: [3000]))
        #expect(result.name == "site")
    }

    @Test func `databases ask first and macOS services are locked`() {
        #expect(classify("/opt/homebrew/opt/postgresql@17/bin/postgres").isDatabase)
        let control = "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"
        #expect(classify(control, ports: [5000, 7000]).lock == .airPlay)
        #expect(classify("/usr/libexec/rapportd").lock == .macOS)
    }

    @Test func `other users' ports are grouped, named and locked`() throws {
        let result = Classifier().classify([
            Netstat.Listener(port: 22, isLoopback: false, processName: "launchd", pid: 1),
            Netstat.Listener(port: 22, isLoopback: false, processName: "launchd", pid: 1),
        ])
        let process = try #require(result.first)
        #expect(result.count == 1)
        #expect(process.name == "Remote Login")
        #expect(process.lock == .otherUser)
        #expect(!process.terminalCommand(for: 22).contains("kill"), "launchd must never be killed")
    }
}
