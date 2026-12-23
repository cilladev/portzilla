# Architecture

Portzilla is a Swift 6 package with no dependencies. It targets macOS 14.

```
ProcessTable ──▶ Classifier ──▶ PortStore ──▶ SwiftUI views
Netstat      ──▶    names        state         in a panel
```

| Folder | What it holds |
|---|---|
| `System/` | Reading ports, naming processes, stopping them |
| `Model/` | `PortProcess`, `PortStore` (all state and actions), settings |
| `Views/` | SwiftUI views and the theme |
| `App/` | Menu bar icon, panel window, shortcut, login item, demo data |

## Reading ports

`ProcessTable` uses `libproc`, the process API built into macOS. It gives each listening process's ports, path, arguments, folder, start time and memory without launching a program.

`libproc` only shows the current user's processes. macOS keeps the full port table for its own tools, so `Netstat` runs `/usr/sbin/netstat` to find ports that other users own, such as Remote Login. That is what makes "3001 is free" true.

| | How often | Programs launched |
|---|---|---|
| Panel closed | Every 5 seconds | None |
| Panel open | Every 2 seconds | `netstat` |

With the menu bar number set to "All ports", `netstat` also runs while the panel is closed.

`LiveSystem` is an actor, so this work stays off the main thread. `PortStore` publishes a new list only when something changed.

## Naming processes

`Classifier` checks these in order:

1. **macOS services** by path. These are locked, because macOS restarts them.
2. **Known tools** such as Postgres, Redis and Docker.
3. **Projects.** The process is a language runtime, or a program built inside the project. The name is the folder that holds `.git`, or else the nearest manifest such as `package.json`.
4. **Other scripts**, then **apps**.

An assistant or editor that runs inside a project folder is not that project. "Stop all" ends every project, so this rule protects them.

Portzilla never looks inside Documents, Desktop or Downloads, because macOS would ask for permission. Projects there are named after their folder.

## Stopping a process

```
Stop ──▶ SIGTERM ──▶ gone within 3 seconds ──▶ row disappears
                └──▶ still running ──▶ "Force stop" ──▶ SIGKILL
```

- macOS reuses process IDs. The start time is checked before every signal, so a new process with an old ID is never stopped.
- When a server and its workers share a port, only the server is shown. Stopping a worker would make the server start another.
- Workers can outlive their server. Ports are read again after a stop, and a port that is still held is reported as in use.
- The highlighted row stays highlighted when new servers appear, so Stop always acts on the row in view.
- Processes of other users are locked. Portzilla never asks for a password.

## Testing

`PortSystem` is the boundary to macOS. The store's tests and the demo replace it. One test starts a real server, finds it and stops it.

`make demo` runs with sample data. Debug builds also accept `--dark`, `--light`, `--settings`, `--query`, `--expand`, `--ask` and `--snapshot`, which saves the panel as an image.
