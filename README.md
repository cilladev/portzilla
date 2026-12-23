# Portzilla

[![Tests](https://github.com/cilladev/portzilla/actions/workflows/test.yml/badge.svg)](https://github.com/cilladev/portzilla/actions/workflows/test.yml)

A macOS menu bar app that shows which project is using each port, and stops it.

![Portzilla in light and dark mode](docs/portzilla-v2.png)

## Install

```bash
git clone https://github.com/cilladev/portzilla.git && cd portzilla
make install
```

This builds Portzilla, puts it in Applications, starts it, and sets it to open at login. Look for the three fins in the menu bar. You can turn off opening at login in Portzilla's settings.

It needs macOS 14 or later, and Xcode 26 or later to build.

## What it does

- **Names the project.** A row says `storefront`, `Next.js, web`, not `node`.
- **Finds a port.** Type `3000` to see what uses it, or that it is free.
- **Stops politely.** A process is asked to quit. If it doesn't, you choose whether to force it.
- **Asks first** before stopping a database, or a process that holds several ports.
- **Explains locked ports.** AirPlay Receiver uses 5000 and 7000, for example, and Portzilla says how to turn it off.
- **Shows who can connect:** this Mac only, or devices on your network.

## Keyboard

| Key | Action |
|---|---|
| `⌃⌥P` | Open or close Portzilla from any app |
| `↑` `↓` | Move |
| `↵` | Open in the browser, or show details |
| `→` `←` | Show or hide details |
| `⌘⌫` | Stop |
| `esc` | Go back, clear the search, or close |

## Development

```bash
make run      # run with your real ports
make demo     # run with sample data
make test     # run the tests
make bundle   # build Portzilla.app here
make icon     # redraw the app icon
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it works. [design/portzilla-prototype.html](design/portzilla-prototype.html) is the interactive design.

`make install` signs the app for your own Mac. To share it, run `make bundle SIGN_WITH="Developer ID Application: …"` and notarize the result.

## License

MIT
