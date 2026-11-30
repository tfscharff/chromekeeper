# chromekeeper

Keeps Google Chrome running on Windows with its windows hidden, behind a Chrome icon in the
system tray (by the clock).

Chrome exits when its last window closes. That disconnects browser extensions that other
programs rely on, such as the Claude extension that lets Claude Code drive Chrome. chromekeeper
starts Chrome whenever it is not running, hides the window it opens, and gives the window back
when you ask for it.

## What it does

- Every 5 seconds: if Chrome is not running, start it and hide its window.
- Tray icon menu:
  - **Show Chrome** (or double-click the icon): brings the hidden window back, tabs intact.
  - **Hide Chrome to the tray**: hides every Chrome window without closing it.
  - **Pause**: lets Chrome stay closed until you untick it.
  - **Open log**, **Exit chromekeeper** (shows any hidden window first).
- The icon's tooltip says whether the Claude extension helper is connected. Changes are logged.
- If Chrome exits five times in five minutes, chromekeeper pauses itself and says so.

Closing a Chrome window with the X still closes it. If it was the last one, Chrome exits and
chromekeeper starts it again, hidden, within a few seconds.

Starting Chrome from its usual shortcut while a window is hidden opens a second window. To get
the hidden one, with its tabs, use **Show Chrome** in the tray.

## Why a hidden window

Chrome started with `--no-startup-window` exits at once unless Chrome's own background mode is
keeping it alive, which depends on a Chrome setting and on an installed extension asking for it.
A normal window that is hidden works regardless. Both were tried on 2026-11-29: the windowless
start left no Chrome process; the hidden window kept Chrome and the Claude helper running.

## Commands

```powershell
.\chromekeeper.ps1 -Install     # start now and at every sign-in
.\chromekeeper.ps1 -Status      # keeper, Chrome, windows, Claude helper, last log lines
.\chromekeeper.ps1 -Uninstall   # stop, show hidden windows, remove the sign-in entry
.\chromekeeper.ps1 -Version
```

`-Install` writes a per-user Run entry (`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`),
so it needs no administrator rights. The entry runs `run-hidden.vbs`, which starts the keeper
with no console window.

Requires PowerShell 7 (`pwsh`).

## Configuration

`config.json`; every key is optional.

| Key | Default | Meaning |
| --- | --- | --- |
| `chrome.exePath` | found in the registry | Path to `chrome.exe` |
| `chrome.arguments` | none | Extra arguments when starting Chrome |
| `chrome.windowTitleSuffix` | `Google Chrome` | How a browser window's title ends |
| `keeper.pollIntervalSeconds` | 5 | How often to check Chrome is running |
| `keeper.extensionCheckSeconds` | 30 | How often to check the Claude helper |
| `keeper.maxStarts` / `startWindowMinutes` | 5 / 5 | Restart limit before pausing |
| `keeper.claudeHostPattern` | `Claude-NativeHost` | Text identifying the Claude helper process |
| `logging.directory` | `%LOCALAPPDATA%\chromekeeper` | Log folder |
| `logging.maxSizeMB` | 1 | Size at which the log rotates (one old file kept) |

## Testing

```powershell
.\tests\syntax-check.ps1
.\tests\Run-Tests.ps1      # Pester 5+
```

The tests cover configuration, logging and the keeper's decisions. The tray icon and the window
handling are tested by hand:

1. `.\chromekeeper.ps1 -Install`, then `-Status`: keeper running, Chrome running.
2. Close every Chrome window. Within about 10 seconds `-Status` shows Chrome running again with
   1 hidden window, and the log says it started and hid Chrome.
3. Double-click the tray icon: the window appears. Choose Hide Chrome to the tray: it goes.
4. Tick Pause, close Chrome: it stays closed. Untick: it comes back.
5. Exit chromekeeper: the hidden window is shown and the icon goes.

## License

MIT. See `LICENSE`.
