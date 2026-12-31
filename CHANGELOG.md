# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.43] - 2026-12-30

### Fixed
- **Turning on *Run as Administrator* no longer fails without a word in a portable copy that Windows still marks as downloaded.** Windows refused the start, and the setting went off again. When such a copy was started with the setting already on, it ran with normal rights and did not say so. Now Windows shows its warning about downloaded programs. When you choose **More info** and **Run anyway**, it asks for your permission as usual. A No still brings no message.

## [1.0.42] - 2026-12-29

### Removed
- **Windows 10 is no longer supported.** From this version on the app is made for Windows 11 and tested only there. On Windows 10 it no longer looks for updates. Versions before this one still offer updates there.

### Changed
- **Turning *Run as Administrator* on or off no longer takes *Run on login* away from another copy.** The login task changes only when it starts this copy, or a copy that no longer exists. To switch it to this copy, turn *Run on login* off and on again.
- **With *Run as Administrator* on, the app runs from a protected copy** in `C:\Program Files\minimize-to-tray-protected` that only administrators can change. Windows asks once more after each update. Turning the setting off, or uninstalling, removes the copy. The README says what can stay.
- **Hidden windows stay in the tray when you turn *Run as Administrator* on or off.** Before, the app asked about them in the dialog for windows left hidden. For windows of programs that run as administrator, a second copy of the app stays until the last of them is back or closed.
- **With *Run as Administrator* on, the browser, the update check and the installation of an update run with your normal rights.**

### Fixed
- **A window that closes, or that its own program hides, just while it is being hidden** no longer gets a tray icon for a moment.
- **On an account that uses an administrator's password for *Run as Administrator*,** the app keeps your settings, your list of hidden windows and your login task. It took those of the administrator's account.

## [1.0.41] - 2026-12-27

### Fixed
- **"Run on login" no longer shows as on when it starts a copy that is gone.** When Windows does not let the app repair that, a notification says so and what to do. The same holds when you turn it on and Windows refuses.
- **With administrator rights, the app no longer takes over the login task of another Windows account because that account's copy looks gone.**
- **When *Run as Administrator* cannot be switched, a notification says so.** The setting went back without a word. A No to Windows' question still brings none.
- **When you change both settings in the About window and Windows refuses to turn *Run on login* off, *Run as Administrator* stays as it is, too.** A notification says what to do.
- **When the installation of a downloaded update cannot be started, the message has Windows' reason.**
- **`tray-diag.log` has the reasons** when the login task cannot be changed, when the app cannot restart with other rights, and when an update cannot be downloaded or installed.
- The times in the logs and in the diagnostic text no longer follow the calendar chosen in Windows.
- **Three messages say more plainly what they mean:** the one when Windows adds no tray icon, the question whether to keep waiting for the copy that is already running, and the two sentences about `Win+Shift+Z` and middle-click in the About window and the hover texts.

## [1.0.40] - 2026-12-27

### Added
- **The installer, the portable zip and each update carry the license texts** of the app and of the parts by others inside it. `THIRD-PARTY-NOTICES.md` names each part, its version, its license and where its source is. The source of the bundled AutoHotkey lies beside the downloads of the release.
- **The README says how to remove the app**, what can stay behind and how to clear it.

### Fixed
- **"Run on login" and "Run as Administrator" in the About window can be read in the dark theme.** On Windows 11, the two labels were black on dark gray.

## [1.0.39] - 2026-12-26

### Fixed
- **After a hide, the window right behind the hidden one comes to the front**, also when another window is always on top. That other window got the front, and what you typed went there.

## [1.0.38] - 2026-12-26

### Fixed
- **What you type no longer goes to a window you have just hidden.** The hidden window kept the keyboard, so what you typed reached a program you could not see. Now the next open window comes to the front, or the desktop when no other window is open. Only a program that stops responding at that very moment can still keep the keyboard.
- **Middle-click inside Windows Terminal no longer sends the whole window to the tray.** Terminal calls every spot of its window a title bar, its text and its tabs too. Only the empty part of its tab bar counts now.
- **Middle-click on the empty title bar of File Explorer works.** That part belongs to a window inside the window, which was never asked.
- **Middle-click hides the window you clicked**, also when the mouse has moved on to another one by the time the click is handled.
- **Middle-click keeps working after the app was busy.** When a program answers too late about a click several times, Windows can stop asking it, without a word. Middle-click then did nothing until the app was restarted. The app now gives up in time.
- **A program that does not respond no longer freezes the app.** A click on its tray icon, or `Win+Shift+Z` on its window, held up every hotkey and tray icon until the program responded again. Now the app waits about two seconds at most for each window, and then a notification says that the program is not responding. During that wait, a middle-click on the title bar of another window goes to that program and does not hide the window. Another `Win+Shift+Z` or a click on another tray icon during that wait is lost; do it once more. A hidden window comes back by itself once it responds, and a visible one is not hidden. The same holds for `Win+Shift+Z` on the window marked "(Not Responding)" that Windows shows in the place of a frozen one after a few seconds.
- **The app no longer takes the keyboard when the last open window goes.** The window it receives its tray clicks with was meant to be hidden, but was only off the screen, so Windows could put it in front. What you typed then went nowhere. With *Run as Administrator* on, other programs could also not move the mouse or press keys until you clicked something.
- **Holding `Win+Shift+Z` hides one window.** It went on with the next one for as long as the keys were down.
- **A very long window title no longer stops the record of hidden windows.** With a title of a few thousand characters the file could be written but not read back, so no window was recorded any more, also after a restart. A file with such a title is read again.
- **No more "failed twice" message when the tray icon is there.** When Explorer was busy, the icon could appear after the app had been told that it failed. The window then stayed on screen, and the icon did nothing.
- **A failed update check leaves a line in `tray-diag.log`** with the reason. It left no trace.
- **An update that cannot be installed says so.** When the installation could not be started after the app had closed for it, the old version came back without a word.
- **Two copies of the app no longer take each other's answer** when both check for an update at the same moment.
- **Uninstalling one copy keeps the settings of the other.** When *Run on login* starts another copy that still exists, the theme and *Run as Administrator* stay as they are, as the login task already did.
- `tray-diag.log` is also capped when the path of your profile folder contains ".log".

### Changed
- **The diagnostic key is `Ctrl+Alt+Win+Z`, no longer `Shift+Esc`.** `Shift+Esc` belongs to other programs again; it opens the task manager of Chrome and Edge, for example. Holding the new keys writes the clipboard once.
- **The login task is made for your account's ID (SID) instead of its bare name**, so it cannot be taken for another account of the same name on a PC in a company network. With *Run as Administrator* on, a task that is there already is renewed at the next start. Without it, it is not rewritten: if *Run on login* did not work for you, turn it off and on again once.
- **The window that takes requests to minimize a named window is hidden now**, as the README always said. `FindWindow` finds it as before; an AutoHotkey script needs `DetectHiddenWindows(true)`.
- **Docs** say what happens to hidden windows after a crash and after a restart, and no longer promise that `Win+Shift+Z` works in every app.

## [1.0.37] - 2026-12-25

### Changed
- **Velopack 1.2.0 -> 1.2.161**, the part that installs, updates and uninstalls the app. It brings upstream's fixes from June to September 2026.

## [1.0.36] - 2026-12-25

### Changed
- **AutoHotkey 2.0.26 -> 2.0.35**, the runtime inside `minimize-to-tray.exe`. It brings nine releases of upstream fixes. Since 2.0.33 it uses the C runtime that is part of Windows 10 and 11 instead of a copy of its own, which its authors did to reduce false virus warnings.

## [1.0.35] - 2026-12-24

### Fixed
- **A failed update no longer closes the app for good.** *Update now* closed the app before downloading, so with no connection, or a failed download, it was simply gone. It now keeps running while the update downloads, exits only when the update is ready to install, and shows a message when the download fails or the installation cannot be started.
- **The update check no longer freezes the app.** Every check (at startup, every 5 minutes, when About opens) held up hotkeys, tray clicks and every middle-click in Windows until GitHub answered.
- **You get the version whose notes you read.** If a newer release came out after the notes were shown, its notes are shown before anything is installed. An update check can also no longer install an already downloaded update by itself.
- **Release notes keep all their characters** in the update dialog (arrows, dashes, accents).
- **Theme switching.** Opening About twice no longer leaves its text unreadable after a theme switch, the update, exit and rescue dialogs now follow the switch while they are open, and the tooltip of the sun and the moon says what each one does.
- **Dark mode reaches the parts it was meant to.** Two Windows calls behind it were never found, so menus stayed light in the dark theme. Menus now also follow a theme switch while the app runs.
- **Running Setup again keeps your settings.** It turned *Run on login* back on and reset the theme.
- The exit dialog shows the current number of hidden windows when it is opened again, and the app's images in the temp folder are refreshed by every version.
- **The tray icon announces an update even after Windows cleaned the temp folder.** Without the icon file there, neither the blue dot nor the tooltip appeared, and About had no picture.

### Changed
- **Release safety.** The release workflow builds the version named by the tag, and stops when the source says another one. Its default token is read-only.
- **Build.** `build.ps1` works from a folder with spaces in its path, restores its own tools, reads the changelog as UTF-8 in Windows PowerShell too, and `-SkipHelper` finds the helper of the last full build. It stops when one of the app's images did not make it into the exe.
- **Dependabot.** A grouped actions update is no longer both merged and marked as held. Security updates that are major versions wait for a manual review, which is what already happened.
- **Docs** corrected where they described something the app or the build does not do.

## [1.0.34] - 2026-12-24

### Fixed
- **Middle-click on a title bar now works wherever the window is.** The check for "is the cursor on a title bar" used a position relative to the active window instead of the screen, so it only worked when the two happened to line up. It could also miss a title bar completely, or take a click inside a window for one.
- **Windows can no longer be lost while hidden.** In each of these cases a hidden window ended up with no tray icon and no record to bring it back:
  - exiting, or starting the app again, while the *Restore hidden windows* dialog was still open;
  - restoring a window Windows does not let the app show (an elevated window, after *Run as Administrator* was turned off). It now stays in the tray, and a notification says why;
  - hiding another window of the same app while *Restore All* was running;
  - uninstalling with windows in the tray. The uninstaller now shows them first;
  - restoring a window from its tray icon at the very moment it was being hidden;
  - starting the app after a crash while another program, such as a virus scanner, held the file that lists the hidden windows;
  - *Leave Hidden* when the record of hidden windows could not be written. Those windows are now shown instead;
  - running an installed and a portable copy at the same time. Each removed the other's windows from the list of hidden windows.
- **The app starts normally after a crash when Windows uses another calendar**, such as the Persian or the Hijri one. The time of each hidden window was written in that calendar and could not be read back.
- **The desktop, the taskbar and the app's own dialogs can no longer be minimized to the tray** with `Win+Shift+Z` or middle-click.
- **The tray menu lists every window.** Windows with the same title shared one entry, so only one could be picked. An `&` in a title is now shown.
- **A window is counted once**, also when its app showed it again by itself before it was minimized a second time. Windows that close while the rescue dialog is open no longer leave a dead tray entry.
- **A window that refuses to hide no longer gets a tray icon.** A notification explains it instead.
- **Restore All no longer stops with an error** when a window closes while it runs.
- **Starting or uninstalling the app while it runs as administrator works.** Windows blocked the request to close the running copy, which ended in a "Could not close the previous instance" prompt. If the running copy still does not close, a message says what to do.
- **Run on login shows what is really set.** The checkbox changed even when Windows refused the change. A login task whose copy of the app was moved or deleted is now repaired at startup. A task that starts another copy that still exists is left alone, also when the app runs as administrator or is uninstalled.
- **No endless restarts** when *Run as Administrator* is on and Windows does not grant elevation.
- **A per-app tray icon that Windows dropped comes back** within 30 seconds, not only when the app's own icon was lost too.
- **`tray-diag.log` is capped** at 1 MB plus one older file. It grew by about 50 MB a year.
- `Win+Shift+Z` with no active window no longer shows an error, and each new per-app tray icon no longer leaks an icon handle.

### Changed
- **Microsoft Store apps get a tray icon each.** They were all grouped under `ApplicationFrameHost.exe`, so *Close All* for one closed the others too.
- **Docs: where the version comes from.** README's build section and `build.ps1`'s `-Version` help now say that `$Version` in `build.ps1` and `APP_VERSION` in `minimize-to-tray.ahk` must match, and that the build stops when they do not. README still suggested `.\build.ps1 -Version '1.0.X'` to stamp any version, which 1.0.33's version check refuses unless `APP_VERSION` matches.

### Added
- Regression tests for the window and tray core (`tests/run-tests.ahk`).

## [1.0.33] - 2026-11-21

### Fixed
- **The program's file version now shows the app's version, not AutoHotkey's.** `minimize-to-tray.exe` reported 2.0.26 (the version of the AutoHotkey runtime it is built on) as its file and product version, in Explorer's Details tab and anywhere else that reads it. It now reports the release version, 1.0.33, the same version the About box shows. The build now checks this and refuses to produce an exe that reports the wrong version.

## [1.0.32] - 2026-11-20

### Added
- **Minimize a named window on request.** Another program can post the registered message `minimize-to-tray.HideHwnd.v1` to the hidden `minimize-to-tray-stub` window, with a window handle in `wParam`, and exactly that window is minimized to the tray. The stub window carries a property of the same name so a caller can tell the running version supports it, and the message passes the UIPI filter, so it also reaches the app when it runs as administrator. `Win+Shift+Z` minimizes the window that is active when the app handles the keypress; when the app is busy for a moment (its tray-icon check holds hotkeys back), a scripted keypress could land on a window that opened in the meantime. A named request cannot. Requests for a hidden, child, own or shell window are refused and logged in `tray-diag.log`.

### Changed
- **CI: American-spelling gate.** `build-and-test` now runs the gate from `bilbospocketses/american-spelling` (pinned to v1.0.2 by commit SHA), which fails a pull request whose added lines or commit messages use British spelling. Its checkout is now a full clone (`fetch-depth: 0`) because the gate diffs from the merge-base with `main`.

## [1.0.31] - 2026-07-28

### Fixed
- **Theme pill now actually renders with rounded corners.** 1.0.30 shaped the pill by clipping its controls with a window region (`SetWindowRgn`); the region registers, but Windows 11's composited rendering ignores it when painting these child controls, so the pill drew as a square-cornered box — with the glyphs top-aligned instead of centered. The pill (silhouette, fills, glyphs) is now pre-rendered into an anti-aliased bitmap at the display's physical pixel size, which fixes the corners and centering and is DPI-proof at any scale factor.

### Changed
- **The theme pill is now a true 50/50 split control.** Each glyph owns exactly half the pill, centered horizontally and vertically in its half, and the halves are shaded independently: the active mode's half gets a lighter fill and the inactive half a darker one, in both themes. Previously the whole pill shared one fill and only the glyph tints changed.

## [1.0.30] - 2026-07-27

### Changed
- **Theme toggle is now a pill switch showing both modes at once.** The About dialog's single swapping sun/moon icon is replaced by a rounded pill holding a sun and a moon side by side, each about a third smaller than the old icon: the active mode's glyph is colored (gold sun in light mode, moonlight-blue moon in dark mode) and the inactive one is greyed out. Clicking a glyph selects that mode (clicking the already-active one does nothing); clicking the pill background toggles, and the "Switch to <theme> theme" hover tooltip covers the whole pill.
- **Moon glyph switched from the color-emoji crescent to the monochrome Segoe UI Symbol crescent** (U+263E) so it can actually be tinted/greyed — the emoji glyph is color-locked and ignores text color.
- The update-available dot keeps its exact position, now anchored to the pill instead of the old single icon (both in the About layout and the live-inject path).

## [1.0.29] - 2026-07-18

### Fixed
- **Tray-icon-loss detection now catches an icon that is already missing at startup.** The heartbeat previously discovered the built-in tray icon's ID just once, ~3 s after launch, and assumed it was present then; if the icon wasn't registered at that instant it logged `NOT-FOUND` and reported `ahkIcon=unknown` for the rest of the session. Because the loss alert and self-heal only fired on a present→absent *transition*, an icon that failed to appear at startup was never detected, never self-healed, and never alerted — the exact failure the telemetry exists to catch. The ID is now fixed at its known value (`0x404`) and probed every heartbeat, so a missing icon reads as `ABSENT` whether it vanished mid-session or was gone before the first probe, and is self-healed + logged either way. Persistent outages retry the self-heal about every 5 min and alert once per episode rather than every 30 s.
- **Tray icon now re-registers itself the moment the shell drops it, instead of only within 30 s.** The built-in tray icon was registered once at startup and never re-added, so when the notification area was rebuilt (a display change, session unlock/RDP, resume, or a logon race) the shell silently dropped it and — because the app runs elevated — the shell's `TaskbarCreated` re-add broadcast was filtered out by UIPI before the handler could react. The app now (a) allows `TaskbarCreated` through the UIPI message filter via `ChangeWindowMessageFilterEx`, and (b) proactively probes-and-re-registers the icon on the display/power/session events that coincide with the loss (and a couple of times during the first seconds after launch). Recovery is now effectively instant and flicker-free, so an elevated user should no longer see the tray icon go missing.

## [1.0.28] - 2026-06-27

### Changed
- Release-pipeline bump to validate the 1.0.27 update-check behavior: a running 1.0.27 install's 5-minute watcher surfaces the tray dot for 1.0.28, and opening About no longer fires a redundant update check. No functional changes from 1.0.27.

## [1.0.27] - 2026-06-27

### Changed
- **Don't re-check for updates once one is already detected.** Opening the About dialog no longer fires an update check when an update has already been found (e.g. by the 5-minute watcher), and the watcher itself stops making redundant network checks once the tray dot is showing. When no update is known yet, the About-open check still runs as before.

## [1.0.26] - 2026-06-27

### Changed
- Release-pipeline bump to validate the 5-minute background update watcher: a running 1.0.25 install detects 1.0.26 on its own (no About-open or restart) and surfaces the tray update dot + "update available" tooltip. No functional changes from 1.0.25.

## [1.0.25] - 2026-06-27

### Added
- **Background update watcher.** The app now re-checks for updates every 5 minutes, so the tray update dot (and the new tooltip below) appear on their own -- no app restart or opening the About dialog required.
- **"Update available" tray tooltip.** When an update is available, hovering the tray icon shows an "Update available - click the icon for details" tooltip, so the blue dot is self-explanatory.

## [1.0.24] - 2026-06-27

### Changed
- Release-pipeline bump to validate the in-tray update-available dot end-to-end: a 1.0.23 install detects 1.0.24 and surfaces the new blue tray dot. No functional changes from 1.0.23.

## [1.0.23] - 2026-06-27

### Added
- **Update-available dot on the tray icon.** When an update is available, the system-tray icon shows a small blue dot in its lower-right corner (mirrors the existing About-dialog dot). Implemented as a pre-composited badged icon (`assets/app-update.ico`) swapped in via `TraySetIcon`; the badge is re-applied whenever the tray icons are re-asserted, so it survives icon recovery.
- **Tray-icon-loss telemetry + self-heal.** Long sessions could lose the always-on tray icon while per-app icons survived and only an explorer restart restored it (the shell drops the AHK icon on an event that does not raise `TaskbarCreated`; the process runs elevated). A 30 s heartbeat now probes the icon's presence and, on a present→absent transition, logs the coinciding power/session/display event and re-asserts the icon so it self-heals — no explorer restart needed. Diagnostics go to `%LOCALAPPDATA%\bilbospocketses\minimize-to-tray\tray-diag.log`.

### Changed
- **Theme toggle icon now indicates the action, not the current state.** In dark mode it shows a sun ("switch to light"); in light mode a moon ("switch to dark") — matching the existing "Switch to <theme> theme" hover tooltip. Previously it showed the current theme (moon in dark, sun in light), which read backwards against the tooltip.
- **`build.ps1` now stamps the `updater-helper` assembly version from `$Version`** (`dotnet publish -p:Version=$Version`), so the helper's file/product version always tracks the packaged Velopack release automatically. Previously the version was set only by `UpdaterHelper.csproj` `<Version>` and bumped by hand — it had drifted (stuck at `1.0.6` until the v1.0.22 sync). The csproj `<Version>` is now a fallback for raw `dotnet build` / IDE builds.

## [1.0.22] - 2026-06-04

### Changed
- **`updater-helper` assembly version synced to the release version.** The helper's `<Version>` had drifted (stuck at `1.0.6` while the app advanced); it now tracks the packaged release (`1.0.22`). Metadata-only — the installed version comes from `vpk pack --packVersion`, so the update mechanism is unaffected; this just keeps the helper exe's own version honest.

## [1.0.21] - 2026-06-04

### Added
- **Update notification dialog.** Clicking the pulsing blue update dot in the About dialog now opens a themed dialog showing the new version and its release notes (what changed), with **Update now** / **Later** buttons — instead of silently downloading and installing. The notes are the new release's `CHANGELOG.md` section, embedded into the Velopack package at build time and read back via Velopack's `NotesMarkdown`. Mirrors the update-notification pattern in the sibling tiny11options project. The dialog is light/dark themed like the About and exit dialogs.

### Changed
- **`build.ps1` now embeds release notes.** Before packing, it extracts the `## [<version>]` section from `CHANGELOG.md` and passes it to `vpk pack --releaseNotes`, so the in-app updater can show what an update contains. A release build now requires a matching CHANGELOG section — the build fails fast if it is absent.
- **`updater-helper.exe check`** now prints the available version **and** its release notes (version on the first line, notes after), up from version-only. The `update` verb is unchanged.

## [1.0.20] - 2026-06-04

### Changed
- **Velopack upgraded to 1.2.0.** Bumped both the `vpk` packaging CLI (`dotnet-tools.json`) and the `updater-helper` `Velopack` SDK reference from `1.0.1` to `1.2.0`, in lockstep. No change to the helper's update logic -- the six update APIs (`VelopackApp.Build().Run()` / `GithubSource` / `UpdateManager` / `CheckForUpdatesAsync` / `DownloadUpdatesAsync` / `ApplyUpdatesAndRestart`) are unchanged; Velopack 1.1.1 + 1.2.0 are Linux/macOS/MSI/robustness fixes that don't touch the Windows GitHub-releases update path.
- **CI: pinned the GitHub-hosted Windows runner to `windows-2025`.** Both `ci.yml` (`build-and-test`) and `release.yml` (`build-and-release`) previously ran on `windows-latest`, which GitHub is migrating to Windows Server 2025 by 2026-06-15; pinning to the explicit label removes the moving target. The plain `windows-2025` image suffices -- the build installs .NET via `actions/setup-dotnet` and compiles AHK with the vendored Ahk2Exe -- so the `windows-2025-vs2026` variant is not needed.

## [1.0.19] - 2026-05-28

### Changed
- **Velopack upgraded to 1.0.1 (GA).** Bumped both the `vpk` packaging CLI (`dotnet-tools.json`) and the `updater-helper` `Velopack` SDK reference from the pre-release `0.0.1589-ga2c5a97` to the `1.0.1` general-availability release, in lockstep. No change to the helper's update logic -- the core update API surface (`UpdateManager` / `GithubSource` / check / download / apply-and-restart) is unchanged. This moves the in-app update mechanism onto Velopack's first stable release.

## [1.0.18] - 2026-05-27

### Fixed
- **App tray icon missing after logon (v1.0.16 follow-up).** The v1.0.16 `TaskbarCreated` handler called `TraySetIcon` which internally uses `NIM_MODIFY` -- but explorer destroyed all icon registrations when it recreated the notification area, so the modify targeted a nonexistent icon and failed silently. Now toggles `A_IconHidden` before `TraySetIcon` to force a full `NIM_DELETE` + `NIM_ADD` cycle, re-registering the icon from scratch.
- **Scheduled task stuck in Running state.** The logon task ran `minimize-to-tray.exe` directly; since the persistent AHK process never exits, Task Scheduler showed the task as "Running" indefinitely. Now uses `cmd.exe /c start` as a fire-and-forget wrapper -- cmd starts the app detached and exits immediately, so the task transitions to Ready within seconds.

## [1.0.17] - 2026-05-27

### Fixed
- **AHK alpha compatibility: uninitialized `ctrlHwnd` in About tooltip handler.** On AHK v2 alpha builds with stricter variable initialization rules, `MouseGetPos` could fail without throwing, leaving `ctrlHwnd` uninitialized and crashing on the subsequent `aboutThemeIcon.Hwnd` comparison. Pre-initialize the variable before the `try` block so it always has a value regardless of AHK version.

## [1.0.16] - 2026-05-27

### Fixed
- **Tray icon missing after logon.** The scheduled task could fire before explorer.exe finished creating the notification area, causing `Shell_NotifyIcon` to fail silently — the process ran (hotkeys worked) but was invisible in the tray. Now listens for the `TaskbarCreated` registered message and re-registers the app tray icon and any per-group icons when explorer (re)creates the notification area. Also covers explorer.exe crash/restart during a session.

## [1.0.15] - 2026-05-27

### Added
- **Run as Administrator** setting. New checkbox in the About dialog and tray right-click menu. When enabled, the app relaunches elevated (UAC prompt) and persists the preference in the registry (`HKCU\Software\bilbospocketses\minimize-to-tray\RunAsAdmin`). Future logins start elevated automatically via the scheduled task's "Run with highest privileges" flag. Toggling off relaunches non-elevated immediately via `explorer.exe` shell delegation (the running non-elevated Explorer launches the new instance at its own integrity level). The setting is independent of Run on login — the elevation preference persists even when the scheduled task doesn't exist.
- **Startup elevation enforcement.** If the `RunAsAdmin` registry preference is set, any launch (manual or scheduled task) triggers UAC automatically before the app appears. Declining UAC lets the app continue non-elevated.
- **Automated release workflow.** New `release.yml` triggers on `v*` tag push — builds via `build.ps1`, generates SHA256SUMS, attests build provenance via Sigstore, and publishes the GitHub Release with all Velopack assets via `softprops/action-gh-release`.
- Elevation troubleshooting section in README: when `Win+Shift+Z` or middle-click fails on certain windows, the cause is usually an elevation mismatch (app running elevated, tray utility not).

### Changed (About dialog)
- Settings checkboxes (Run on login, Run as Administrator) now tally pending state while the dialog is open. Changes are applied on OK — X and Escape discard. No mid-dialog relaunches.

### Changed
- **Run on login now uses a Windows Scheduled Task** instead of the `HKCU\...\Run` registry key. The COM Task Scheduler 2.0 API creates a per-user logon-triggered task named `minimize-to-tray`. Existing registry Run entries are migrated to a scheduled task on first v1.0.8 launch and the registry value is deleted. This unifies both settings under a single mechanism — toggling "Run as Administrator" is a simple RunLevel adjustment on the same task.
- `--veloapp-install` creates a scheduled task (not a registry key) for the Run-on-login default.
- `--veloapp-uninstall` deletes the scheduled task (in addition to wiping the app registry key).

## [1.0.7] - 2026-05-24

### Added
- **Rescue mode.** Hidden windows are now tracked at `%LOCALAPPDATA%\bilbospocketses\minimize-to-tray\hidden.json` so a crash / force-kill / unclean exit no longer orphans windows. On next launch, if validated survivors exist (window still alive + PID + path match), a modal dialog appears with checkboxes per row: **Restore Selected** sends checked rows back to view and the rest back to the tray; **Restore All** brings everything back; **Send All to Tray** re-registers everything as tray-managed without re-hiding (entries already represent in-memory state after the call). Esc / Close-X behave like Send All to Tray. Atomic write via temp-file + `MoveFileEx` keeps the state file consistent under all exit paths.
- **Exit confirmation dialog.** Right-click the always-visible tray icon → Exit now asks "Restore & Exit" / "Leave Hidden" / "Cancel" if any windows are currently tray-managed. **Leave Hidden** is the use-case for crash recovery: windows stay hidden across the exit and next launch's rescue dialog will surface them. Zero-window fast-path skips the dialog entirely. Non-user-initiated exits (logoff, shutdown, Velopack update) keep the safe default: restore everything.
- **`Shift+Esc` diagnostic hotkey.** Snapshots the active window's Win32 + DWM state (HWND, class, title, process, path, rect, GWL_STYLE, GWL_EXSTYLE, GA_ROOTOWNER, DWMWA_CLOAKED, DWMWA_SYSTEMBACKDROP_TYPE) to the clipboard. Designed to characterize windows where `WinHide` is silently ignored (Electron / Chromium with Win11 system backdrops) so a future release can target the fix.

### Changed
- **Native Win11 dark/light theming for child controls.** Buttons, ListView, and checkboxes in the rescue / exit / About dialogs are now themed via uxtheme's `SetPreferredAppMode` + `AllowDarkModeForWindow` + `SetWindowTheme("DarkMode_Explorer"|"Explorer")` — the same engine File Explorer / Settings / Notepad++ use. Real hover / pressed states, real focus rings, real default-button accent borders, no hand-painted approximations. Replaces what was originally drafted as `BS_OWNERDRAW` + `WM_DRAWITEM` GDI owner-draw (~15 years dated, and AHK silently drops the `+0xB` option on `AddButton`).
- **Rescue dialog header.** Native LV header is suppressed (`-Hdr`); three bold Text labels above the ListView serve as column headers, framed with a 7-line grid (5 vertical separators positioned via `LVM_GETCOLUMNWIDTH` + device-pixel `SetWindowPos` for pixel-perfect alignment with the LV body grid at any DPI scale; 2 horizontal dividers). `gridLine` palette entry tuned to match the LV body's auto-drawn grid color in both themes.
- **"Hidden at" column shows local time.** Storage stays ISO 8601 UTC for portability; display converts to local "HH:mm" via `A_Now - A_NowUTC` offset.
- **Exit dialog body shortened.** "Restore all before exiting or leave hidden? Hidden apps can't be recovered after log off or restart." Replaces a longer paragraph.

## [1.0.6] - 2026-05-23

### Added
- `/devsimulateupdate` command-line flag: dev/smoke-test flag that short-circuits the helper call and flips `UpdateAvailable` on the next `CheckForUpdateAsync` tick (startup +5s OR on About open). Demonstrates the v1.0.5 live-inject behavior end-to-end without needing to publish a fake newer release. Companion to the existing `/devshowdot` flag (which forces the dot present from the first About open instead).

## [1.0.5] - 2026-05-23

### Added
- Update-available blue dot is now live-injected into an already-open About dialog when the update check (fired either at startup or on About open) detects a newer release. Previously, the dot only appeared on the NEXT About open after a positive check. New `AddUpdateDotToAbout()` helper bails cleanly if About isn't open, the dot is already present, or the theme icon (which anchors the dot's position) is missing.

## [1.0.4] - 2026-05-23

### Fixed
- Brief console window flash when `updater-helper.exe` runs the update check. `UpdaterHelper.csproj` `<OutputType>` changed from `Exe` (console subsystem) to `WinExe` (windows subsystem) so Windows no longer allocates a console at process start. stdout / stderr still pipe back to AHK because the parent launches with redirected handles.

### Added
- Fire an update check whenever the About dialog opens (in addition to the existing 5-seconds-after-startup check). If the user keeps the app running for a long time and opens About, the dot reflects the latest state. Helper call is scheduled via `SetTimer(CheckForUpdateAsync, -1)` so the dialog renders first. If an update is detected while About is already open, the dot appears on the next open (live-injecting into an open dialog is deferred).

## [1.0.3] - 2026-05-23

### Added
- Light / Dark theme toggle in the About dialog. Click the sun ☀ / moon 🌙 glyph in the top-right corner to flip; the dialog re-styles live (no reopen). Theme persists across launches at `HKCU\Software\bilbospocketses\minimize-to-tray\Theme`.
- Fresh installs seed the initial theme from the user's Windows Apps theme (`HKCU\...\Themes\Personalize\AppsUseLightTheme`) via the `--veloapp-install` hook. Existing v1.0.0 / v1.0.1 / v1.0.2 users updating to v1.0.3 get a one-time seed from the Windows theme on first launch and persist it.
- When the update-available blue dot is present, it now sits to the **left** of the theme toggle (12px gap) instead of in the top-right corner.

### Changed
- Native Checkbox (Run on login) and OK Button get best-effort label recoloring across themes; their box/button rendering stays Windows-native (documented out of scope for v1.0.3).

## [1.0.2] - 2026-05-23

### Added
- Show About dialog automatically once after a fresh install, so the user sees (and can immediately opt out of) the Run-on-login default. Subsequent launches behave as before. (Updates from v1.0.0 / v1.0.1 do NOT trigger the post-install About — only fresh installs do.)
- Default Run-on-login to ON for fresh installs. Existing v1.0.0 / v1.0.1 users updating to v1.0.2 retain whatever Run-on-login setting they already had.

### Changed
- `--veloapp-uninstall` now also wipes the entire `HKCU\Software\bilbospocketses\minimize-to-tray` registry key (in addition to the existing Run-on-login value cleanup) so no app-scoped state lingers post-uninstall.

## [1.0.1] - 2026-05-23

### Fixed
- Velopack lifecycle-hook handling. The main `minimize-to-tray.exe` is a native AHK-compiled binary (not .NET), so it didn't recognize the `--veloapp-install` / `--veloapp-updated` / `--veloapp-obsoleted` / `--veloapp-uninstall` args that Velopack passes during install / update / uninstall. The installer would launch the app normally and wait for the hook to exit, eventually surfacing "the application install hook failed". The hook handler now exits cleanly on any `--veloapp-*` arg, and `--veloapp-uninstall` additionally wipes the Run-on-login registry value so Windows doesn't keep trying to launch a no-longer-installed exe at login.

## [1.0.0] - 2026-05-23

### Added
- Initial release. Minimize the focused window to the system tray via `Win+Shift+Z` or middle-click on a title bar.
- Group minimized windows by process executable name; one tray icon per group with the app's own icon.
- Left-click a per-group tray icon to restore the most recently minimized window (LIFO).
- Right-click a per-group tray icon for a per-window picker plus Restore All / Close All.
- Always-visible app tray icon. Single left-click opens About; right-click opens a menu with **About** / **Run on login** (checkmark reflects state) / **Exit**.
- **Run on login** toggle (writes to `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`). Surfaced both in the About dialog (centered checkbox) and the tray right-click menu, kept in sync.
- About dialog: custom Gui with embedded app icon, version, shortcut reminders, a top-right pulsing blue update-available dot (click to download + apply via Velopack), and a clickable GitHub URL.
- Event-driven cleanup of tray icons when tracked windows die externally (`SetWinEventHook(EVENT_OBJECT_DESTROY)`).
- On exit, every hidden window is restored automatically.
- Shipped via Velopack: `minimize-to-tray-win-Setup.exe` installer + `minimize-to-tray-win-Portable.zip` portable archive. AutoHotkey runtime bundled into the executable; no AutoHotkey install required on the target machine.
- Velopack-managed in-place update flow via a small `updater-helper.exe` (.NET 10, Velopack.Sdk.UpdateManager, GitHub Releases feed source).
- Vendored build dependencies (AutoHotkey v2.0.26 runtime + Ahk2Exe v1.1.37.02a2 compiler) under `dependencies/`; vpk (Velopack CLI) pinned to 0.0.1589-ga2c5a97 via `dotnet-tools.json`. Repo is fully self-contained -- a fresh clone can build from source with only .NET 10 SDK + PowerShell installed.
- `build.ps1` (PowerShell 5.1+) chains Ahk2Exe -> `dotnet publish` updater-helper -> `vpk pack` -> Setup.exe + Portable.zip + .nupkg + RELEASES feed.

### Security
- Repo hardened to CM-parity security baseline per the lockdown protocol: Dependabot alerts + automated security updates + secret scanning + push protection + Private Vulnerability Reporting all enabled. Actions allowlist active with `sha_pinning_required: true`. Squash-only merge policy. Branch ruleset on `main`: required signatures + linear history + PR-only changes + required status checks (`build-and-test` + `Scorecard analysis`). Tag ruleset on `refs/tags/v*`: required signatures + non-fast-forward + no deletion.
- All workflow actions SHA-pinned to commit objects with precise `# vX.Y.Z` comments per the OpenSSF Scorecard imposter-commit verifier + Dependabot version-tracking lessons.

[Unreleased]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.22...HEAD
[1.0.22]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.21...v1.0.22
[1.0.21]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.20...v1.0.21
[1.0.20]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.19...v1.0.20
[1.0.19]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.18...v1.0.19
[1.0.18]: https://github.com/bilbospocketses/minimize-to-tray/releases/tag/v1.0.18
[1.0.17]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.16...v1.0.17
[1.0.16]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.15...v1.0.16
[1.0.15]: https://github.com/bilbospocketses/minimize-to-tray/releases/tag/v1.0.15
[1.0.7]: https://github.com/bilbospocketses/minimize-to-tray/releases/tag/v1.0.7
[1.0.6]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.5...v1.0.6
[1.0.5]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.4...v1.0.5
[1.0.4]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.3...v1.0.4
[1.0.3]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.2...v1.0.3
[1.0.2]: https://github.com/bilbospocketses/minimize-to-tray/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/bilbospocketses/minimize-to-tray/releases/tag/v1.0.1
[1.0.0]: https://github.com/bilbospocketses/minimize-to-tray/releases/tag/v1.0.0
