# chromekeeper

PowerShell tool that keeps Google Chrome running with its windows hidden behind a system tray
icon, so the Claude extension stays connected. See `README.md` for behaviour.

- Remote: https://github.com/tfscharff/chromekeeper (public), default branch `main`.

## Architecture

```
chromekeeper/
├── chromekeeper.ps1         # Entry point: -Install, -Uninstall, -Status, -Version, or run the keeper
├── run-hidden.vbs           # Starts the keeper with no console window (used by the sign-in entry)
├── config.json              # All settings; every key optional
├── modules/
│   ├── Keeper.psm1          # Config loading and decisions (pure, tested)
│   ├── Logging.psm1         # Log file with rotation at 1 MB
│   └── ChromeWindows.psm1   # user32 P/Invoke: find, hide, show Chrome windows; Claude helper check
└── tests/
    ├── Run-Tests.ps1        # Pester runner
    ├── syntax-check.ps1
    ├── Keeper.Tests.ps1
    └── Logging.Tests.ps1
```

The keeper is a WinForms message loop in `pwsh`: a `NotifyIcon`, a context menu and a one-second
timer (`Invoke-KeeperTick`). All state is `$script:` variables in `chromekeeper.ps1`.

## Things that are easy to get wrong

- `--no-startup-window` does not keep Chrome alive on this PC (tested 2026-11-29). The design
  depends on a real window hidden with `ShowWindow(SW_HIDE)`.
- A hidden window has no `MainWindowHandle`, so windows are found with `EnumWindows`: top-level,
  unowned, class `Chrome_WidgetWin_1`, owned by a `chrome` process, title ending in the
  configured suffix. Edge and Electron apps use the same class; the process check excludes them.
- Never leave a window stranded: every exit path (`Stop-Keeper`, `-Uninstall`, a forced stop)
  shows hidden windows again.
- `-Uninstall` and `-Install` stop a running keeper by writing `keeper.stop` in the log folder,
  which the timer sees; only if that fails is the process killed.
- Local variables must not be named like a parameter (`$status`, `$install`, `$version`):
  PowerShell variable names are case-insensitive and the parameters are `[switch]`.
- The Claude helper is the process `chrome-native-host.exe` under a `Claude-NativeHost` folder.
  Chrome starts it when the extension loads; chromekeeper only reports it.
- Persistence is a per-user Run entry, not a scheduled task, because creating a task needs
  elevation on this PC and a tray icon needs nothing a task adds.

## Testing

```powershell
.\tests\syntax-check.ps1
.\tests\Run-Tests.ps1
```

Tray and window behaviour is tested by hand; the steps are in `README.md`. Testing closes and
reopens Chrome, so say so before doing it.

## Development Notes

- Target: PowerShell 7 (`pwsh`). No external dependencies.
- Logs to `%LOCALAPPDATA%\chromekeeper\chromekeeper.log`; `keeper.pid` sits beside it.
- Commits: Conventional Commits.

## Releasing

A release is a version bump and a tag. There is no package: the tool runs from this folder.
Release after a change to the scripts, modules or `config.json`. A change to docs or tests alone
needs no release.

1. Run the checks in "Testing"; do not release if any fails.
2. Pick the new version by Semantic Versioning 2.0.0.
3. Set `$Script:ChromekeeperVersion` in `chromekeeper.ps1` to it. That line is the only place the version is written.
4. Commit that one file as `chore(release): vX.Y.Z`.
5. Tag the commit with an annotated tag: `git tag -a vX.Y.Z -m "chromekeeper X.Y.Z"`.
6. Push the commit and the tag together: `git push --follow-tags`.
7. Check `.\chromekeeper.ps1 -Version` prints the new version.

The running keeper keeps the code it loaded at start. After a release, the new code takes effect
when the user runs `.\chromekeeper.ps1 -Install` again, which replaces the keeper; say so and
leave that to them.
