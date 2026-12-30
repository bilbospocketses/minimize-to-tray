<p align="center">
  <img src="assets/app.png" alt="minimize-to-tray" width="160">
</p>

<h1 align="center">minimize-to-tray</h1>

<p align="center">A small Windows utility that adds "minimize to system tray" with smart grouping by app.</p>

<p align="center">
  <img src="https://img.shields.io/github/v/release/bilbospocketses/minimize-to-tray?label=release&color=blue" alt="Latest release">
  <img src="https://img.shields.io/badge/platform-Windows%2011-lightgrey" alt="Platform: Windows 11">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="License: MIT">
</p>

## Why

Windows doesn't ship with minimize-to-tray. The existing utilities in this space (RBTray, MinTrayR, TrayIt, various AutoHotkey scripts) are stale, fork-fragmented, or behave inconsistently on modern Windows. This is a focused utility with two triggers, a handful of settings, and consistent behavior across modern Win32 apps. See below for caveats on middle-click behavior with certain apps.

## Install

Two options from the [latest release](https://github.com/bilbospocketses/minimize-to-tray/releases/latest):

- **`minimize-to-tray-win-Setup.exe`** (recommended) — Velopack installer. Per-user install to `%LocalAppData%\minimize-to-tray\`, adds Start Menu + Desktop shortcuts, registers in Add/Remove Programs, and wires up the in-app auto-update path. No UAC prompt. On first install the About dialog pops once so you can opt out of the **Run on login** default (which is ON for fresh installs).
- **`minimize-to-tray-win-Portable.zip`** — extract anywhere and run `minimize-to-tray.exe`. No install, no shortcuts, no Add/Remove entry. It checks for updates and updates itself in place like the installed app, so keep it in a folder you can write to.

The AutoHotkey runtime is bundled into the executable either way — there's nothing to install separately on the target machine.

**First-run note:** Windows SmartScreen will warn about the unsigned installer/executable. Click **More info** -> **Run anyway**. Code signing is a planned follow-up.

### Updates

When a newer version is published to the [Releases page](https://github.com/bilbospocketses/minimize-to-tray/releases), the always-visible **tray icon gains a small blue dot** in its lower-right corner (and its hover tooltip notes the update), and the **About dialog** shows a matching pulsing blue dot to the left of the theme toggle. Click the dot in the About dialog to open an **update dialog** showing the new version and its release notes (what changed) — then choose **Update now** to download and apply it in place, or **Later** to dismiss. The app keeps running while the update downloads and restarts on the new version once it is ready; if the download fails, it says so and carries on.

The update check runs ~5 seconds after each launch, every 5 minutes in the background, and when you open the About dialog — so the dot appears on its own without opening anything. Once an update has been detected the app stops re-checking (opening About won't fire a redundant check). If a check finds an update while About is open, the dot pops in live. On Windows 10, which is not supported, the app does not check for updates.

## Removing it

**First, if you use Run on login:** turn it off in the About window before you remove the app. If you turned it on while minimize-to-tray ran as administrator, turn it off while it runs as administrator too: with normal rights Windows does not allow the change, and the app tells you so.

**Installed with the Setup program:** remove it in Windows' Settings under Apps. This shows any windows that are still hidden, and removes the program, its shortcuts and its settings. It also removes the protected copy that [Run as Administrator](#run-as-administrator) makes. If the login task is still there and only an administrator can remove it, the uninstall asks you about it, and then Windows asks for permission.

**Portable copy:** if **Run as Administrator** is on, turn it off, which removes the protected copy. Then exit the app from its tray menu and delete its folder.

**If Windows says at sign-in that it cannot find minimize-to-tray.exe,** the login task was left behind. Open PowerShell as administrator and run:

```powershell
schtasks /Delete /TN minimize-to-tray /F
```

**What can stay:** for a portable copy, two small pictures in your temp folder and its settings. What can stay of a protected copy is described under [Run as Administrator](#run-as-administrator). Once you no longer use any copy of the app, this removes them:

```powershell
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue "$env:LocalAppData\bilbospocketses\minimize-to-tray", 'HKCU:\Software\bilbospocketses\minimize-to-tray', "$env:TEMP\minimize-to-tray-app.png", "$env:TEMP\minimize-to-tray-app-update.ico"
```

Velopack, which installs and updates the app, also leaves its logs in `%LocalAppData%\velopack`. Other apps can use that folder too, so the command above leaves it alone.

## Usage

Two ways to minimize the current window to the system tray:

- **`Win+Shift+Z`** — minimize the focused window.
- **Middle-click on a window's title bar** — minimize that window.

Another program can also ask for a **named** window to be minimized: post the registered window message `minimize-to-tray.HideHwnd.v1` (`RegisterWindowMessage`) to the hidden window titled `minimize-to-tray-stub` (class `AutoHotkeyGUI`, process `minimize-to-tray.exe`), with the window's handle in `wParam`. `FindWindow` finds it although it is hidden; an AutoHotkey script needs `DetectHiddenWindows(true)` first. That window carries a property of the same name (value 1) when the running version supports it. Only a visible top-level window of another process is hidden; the shell's desktop and taskbar never are.

Windows of the same app collapse under a single tray icon (showing the app's own icon):

- **Left-click** the per-app tray icon → restore the most recently minimized window (LIFO).
- **Right-click** the per-app tray icon → menu listing every minimized window of that app, plus *Restore All* and *Close All*.

The app's own always-visible tray icon (separate from the per-app ones) has its own behaviors:

- **Hover** → tooltip showing the triggers (plus an *Update available* note once a newer version has been detected).
- **Single left-click** → opens **About**.
- **Right-click** → menu with **About** / **Run on login** / **Run as Administrator** (toggles, checkmarks reflect current state) / **Exit**.

When you pick **Exit** with windows still in the tray, the app asks whether to **Restore & Exit** (default — bring everything back to the desktop and close), **Leave Hidden** (close the app but keep windows hidden — they'll resurface on the next launch via the rescue dialog), or **Cancel**. With no windows in the tray, Exit closes the app immediately.

Exits you did not ask for (logoff, shutdown, or an in-place Velopack update) restore everything. After a crash the windows stay hidden until the next launch, which offers them in the rescue dialog described below.

### Crash recovery / rescue mode

If the app exits without cleaning up (a crash, force-killed via Task Manager, or the **Leave Hidden** exit choice), the windows it had hidden in the tray stay hidden — not on the taskbar, no per-app tray icon. On the next launch, the app discovers the survivors (validating each one is still alive and the same process), opens a modal **Restore hidden windows** dialog listing what it found, and offers three buttons: **Restore Selected** brings the checked rows back to the desktop and sends the rest to the tray; **Restore All** brings everything back; **Send All to Tray** registers them as tray-managed without re-hiding (you can then interact with each via its per-app tray icon as normal). Closing the dialog without choosing behaves like Send All to Tray.

Hidden-window state lives in `%LocalAppData%\bilbospocketses\minimize-to-tray\hidden.json`. Only windows whose apps are still running can be recovered. A logoff or restart closes the apps, so their windows are not offered.

### About dialog

The About dialog contains:

- App icon + name + version.
- Trigger reminder.
- **Run on login** checkbox (mirrors the tray menu's toggle). Managed via a Windows Scheduled Task. If you use two copies of the app, for example an installed and a portable one, the task keeps starting the copy it was turned on in. To switch to the other copy, turn **Run on login** off and on again in that copy's tray menu. Turning **Run as Administrator** on or off changes the task only when it starts this copy, or a copy that no longer exists. Installing the app keeps the task as it is when the app was used before.
- **Run as Administrator** checkbox (mirrors the tray menu's toggle). When enabled, the app relaunches elevated. It also starts elevated at login if **Run on login** is on; a login task that starts another copy stays with that copy. When disabled, the app relaunches without elevation. Changes are applied on **OK**; closing with X or Escape discards. [More about it](#run-as-administrator) below; see [Troubleshooting](#minimizing-fails-on-certain-windows-elevation-mismatch) for when you'd want this.
- Clickable GitHub URL.
- **Light / Dark theme toggle** — a pill in the top-right corner showing ☀ and ☾ side by side; the active mode's glyph is in color, the other grayed out. Click a glyph to pick that mode — every open dialog's body and OS title bar re-style live without reopen. Fresh installs default to your current Windows Apps theme.
- Pulsing blue update dot to the left of the theme toggle when a newer version is available — click it to review what changed and choose whether to update. The same blue dot also appears on the always-visible tray icon.

### Run as Administrator

While **Run as Administrator** is on, the app runs from a protected copy in `C:\Program Files\minimize-to-tray-protected` that only administrators can change. Windows asks for permission when you start the app and once after each update. On a PC where all your programs already run as administrator, there is no copy and no question. Turning the setting off, or uninstalling, removes the copy. Windows may ask for permission for that, too. If you answer No, or answer after the uninstaller has finished, or if a file of the copy is in use, a folder of about 3 MB stays in `C:\Program Files\minimize-to-tray-protected`; nothing starts it, and you can delete it.

On an account that is not an administrator, Windows asks for an administrator's password, also at login. Your settings and windows stay your own.

If you answer No after an update, the app runs with normal rights, and Windows asks again at each login until you answer Yes.

When you turn the setting off, hidden windows stay in the tray. For windows of programs that run as administrator, a second minimize-to-tray stays until you have brought back or closed the last of them.

When you turn the setting on or off and the copy that starts then hangs, end it in Task Manager: the copy before it takes the windows back.

You can also start it once with **Run as administrator** in Explorer's menu. With this setting off, that start runs from the install folder, as before; with it on, from the protected copy.

## Known limitations

### Run as Administrator: what stays, and what it cannot see

- Before you delete a portable copy, turn the setting off in it; otherwise its protected copy stays in Program Files, and you can delete it by hand.
- If your Windows profile folder, or the `AppData\Local` folder in it, was moved with a link, the administrator copy cannot read its update answers and the list of hidden windows of an older version.
- **Run on login** stays with a copy on a drive or share that the administrator copy cannot see, also when that copy is gone. Turn it off and on again to switch it.
- If you run the uninstaller itself as administrator while the setting is on, the folder `%LocalAppData%\bilbospocketses\minimize-to-tray` stays, with the app's logs and its list of hidden windows, and so do the two small pictures in your temp folder; you can delete them.

### Middle-click on title bars: pass-through in apps that consume the click

Modern apps with custom-drawn title bars (Chrome, Edge, Firefox, File Explorer, Office, VS Code, and others with tab strips) only report their actual drag-handle region as a "title bar" to Windows. If you middle-click on something *inside* their UI — a Chrome/Edge/Firefox tab, an Explorer tab, an Office ribbon — those apps tell Windows that this spot is not a title bar, so minimize-to-tray leaves the click to them (it typically closes the tab). Middle-clicking on the **empty drag region** at the top of those windows still works for minimizing most of them (but not all).

`Win+Shift+Z` does not depend on the title bar, so it also works in apps that keep the middle click for themselves. For apps that run as administrator, see [Troubleshooting](#minimizing-fails-on-certain-windows-elevation-mismatch).

### Theme does not auto-follow live Windows-wide theme changes

The theme is seeded from the Windows Apps theme on first install (or first launch for users upgrading from pre-v1.0.3), then persisted. If you later flip Windows Light↔Dark system-wide, the About / rescue / exit dialogs stay on whatever you last set. Flip the in-About toggle to bring them back in sync.

### Windows 11 collapsed-tray-icons mode

Per-app tray icons may hide in the overflow flyout. Functionality is identical, but you may want to pin the icons if you prefer them always visible.

### SmartScreen warning on first run

Releases are unsigned today. SmartScreen surfaces a warning on first run — click "More info" → "Run anyway". Code signing is a planned follow-up.

## Troubleshooting

### Minimizing fails on certain windows (elevation mismatch)

If `Win+Shift+Z` or middle-click consistently fails to minimize certain windows, those apps may be running elevated (as Administrator). Windows prevents a non-elevated process from interacting with elevated windows.

The app shows a notification when Windows refuses to hide or show a window; a window it may not show stays in the tray until it can.

**Fix:** enable **Run as Administrator** in the About dialog or tray right-click menu. The app will relaunch with a UAC prompt and persist the preference for future logins.

### "... is not responding, so its window cannot be hidden now"

The program is frozen. After about 5 seconds Windows shows a pale window of its own in its place, with "(Not Responding)" in the title; `Win+Shift+Z` gives the same notification there. A middle-click on that window does nothing. Try again when the program responds.

### A window stays visible after `Win+Shift+Z` or middle-click

Some app + Windows + display-config combinations have intermittently shown the tray icon being created (`WinHide` returning success) but the window staying visibly painted on the desktop. The pattern has been hard to characterize because it's intermittent — the same app that exhibits the bug one day works correctly the next.

**Before filing an issue**, try enabling **Run as Administrator** in the About dialog or tray right-click menu. If the misbehaving app is running elevated, minimize-to-tray needs to match — this is the most common cause of consistent failures against specific apps.

If the issue persists with Run as Administrator enabled, please help us diagnose. While the misbehaving window is **focused**:

1. Press **`Ctrl+Alt+Win+Z`** — the app silently captures the active window's Win32 + DWM state to your clipboard.
2. Open a [new issue](https://github.com/bilbospocketses/minimize-to-tray/issues/new) and paste the clipboard contents into the issue body.
3. Describe what you saw — which trigger (`Win+Shift+Z` or middle-click), what was visible before / after, whether the tray icon appeared, whether `Win+Shift+Z` eventually worked, and anything you'd done with the window just before (resized / maximized / moved between monitors).
4. Note whether **Run as Administrator** was enabled when the issue occurred.

The dump contains window class, title, process name + path, position, Win32 styles, and DWM cloak / system-backdrop state. No personal data beyond the window title (which often contains a file path or document name — feel free to redact before pasting).

## Requirements

- Windows 11 (64-bit).

## Build from source

The repo vendors all build-time binaries under `dependencies/`, so **no AutoHotkey install is required**. The Velopack CLI is pinned in `dotnet-tools.json` and fetched from NuGet by the build.

```powershell
.\build.ps1
```

Output (gitignored, in `dist/`):
- `minimize-to-tray-win-Setup.exe` (Velopack installer)
- `minimize-to-tray-win-Portable.zip` (portable archive)
- `minimize-to-tray-<version>-full.nupkg` (Velopack release package)
- `RELEASES`, `releases.win.json`, `assets.win.json` (Velopack feed manifests)
- `AutoHotkey-<version>-source.zip` (the source of the AutoHotkey that is bundled)

The release version lives in two places that must match: `$Version` in `build.ps1` and `APP_VERSION` in `minimize-to-tray.ahk`. The About box and the exe's file version both come from `APP_VERSION`. A release also needs a `## [X.Y.Z] - YYYY-MM-DD` section in `CHANGELOG.md`. The build stops if the compiled exe's version is not `$Version`, or if that CHANGELOG section is missing, so `.\build.ps1 -Version '1.0.X'` works only when `APP_VERSION` is also `1.0.X`.

At the end `check-notices.ps1` looks into the packages. The build stops when a license text is missing in one of them, or when `THIRD-PARTY-NOTICES.md` does not name a part that is inside.

Requirements:
- Windows PowerShell 5.1+ (ships with Windows 11) or PowerShell 7+.
- .NET 10 SDK (to compile the `updater-helper` companion .exe and to host the project-pinned `vpk` Velopack CLI).
- Internet access for the first build (NuGet packages). The AutoHotkey runtime and Ahk2Exe are vendored.

See [`dependencies/README.md`](dependencies/README.md) for what's vendored, version pins, and the refresh procedure.

## Project layout

```
minimize-to-tray.ahk    The script (AutoHotkey v2)
build.ps1               Build chain: Ahk2Exe -> dotnet publish -> vpk pack
check-notices.ps1       Checks the license texts in the packages, called by build.ps1
THIRD-PARTY-NOTICES.md  The parts by others inside the app, with their licenses
updater-helper/         .NET 10 Velopack update bridge (CLI: `check`, `download`, `apply`)
dotnet-tools.json       Project-pinned vpk (Velopack CLI)
assets/                 App icon (.ico, .png) + source materials
dependencies/           Vendored build-time binaries (AHK runtime + Ahk2Exe)
.github/                Dependabot config + CI / Scorecard workflows
tests/                  Regression tests (Windows only; see tests/run-tests.ahk)
docs/specs/             Design specs
docs/plans/             Implementation plans
```

## License

The `minimize-to-tray` source code is licensed under [MIT](LICENSE).

### Third-party attributions

Three parts by others are inside the app: [AutoHotkey](https://www.autohotkey.com/), [Velopack](https://velopack.io) and the [.NET runtime](https://github.com/dotnet/dotnet). [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) names them and the smaller parts inside them, each with its version, its license and the place of its source.

AutoHotkey is under the GNU General Public License: its own files under version 2 or later, one of them under version 3 or later. Both texts are in that file. The source of AutoHotkey is `AutoHotkey-2.0.35-source.zip`, beside the downloads of the [latest release](https://github.com/bilbospocketses/minimize-to-tray/releases/latest).

The license texts are also in the folder of the program: `%LocalAppData%\minimize-to-tray\current` for the installed app, the folder `current` for the portable one.

[Ahk2Exe](https://github.com/AutoHotkey/Ahk2Exe) only builds the app and is not inside it; see [`dependencies/README.md`](dependencies/README.md).

The MIT license of minimize-to-tray covers the script and all other original code in this repository.
