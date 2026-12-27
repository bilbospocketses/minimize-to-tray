#Requires AutoHotkey v2.0
#SingleInstance Off     ; ReplaceRunningCopy() does it
#WinActivateForce       ; otherwise WinActivate presses Alt when Windows refuses the front at first
Persistent
SetWorkingDir(A_ScriptDir)

; We hide windows via WinHide, then later need to read their titles, activate,
; and close them while still hidden. WinGetTitle, WinActivate, and WinClose all
; respect DetectHiddenWindows for matching - turn it on globally so they find
; our hidden hwnds. WinShow is exempt and works on hidden windows regardless.
DetectHiddenWindows(true)

;==============================================================================
; minimize-to-tray - minimize the focused window to the system tray, grouped by app.
;
; Triggers:
;   Win+Shift+Z                  - minimize the focused window
;   Middle-click on title bar    - minimize that window
;==============================================================================

;------------------------------------------------------------------------------
; Constants - Win32 messages, Shell_NotifyIcon, WinEvent
;------------------------------------------------------------------------------
global WM_USER             := 0x0400
global WM_TRAYCALLBACK     := WM_USER + 1     ; 0x0401
global WM_LBUTTONUP        := 0x0202
global WM_RBUTTONUP        := 0x0205
global WM_CONTEXTMENU      := 0x007B
global WM_NCHITTEST        := 0x0084

global NIM_ADD             := 0x00000000
global NIM_MODIFY          := 0x00000001
global NIM_DELETE          := 0x00000002

global NIF_MESSAGE         := 0x00000001
global NIF_ICON            := 0x00000002
global NIF_TIP             := 0x00000004

global EVENT_OBJECT_DESTROY  := 0x8001
global OBJID_WINDOW          := 0
global CHILDID_SELF          := 0
global WINEVENT_OUTOFCONTEXT := 0

global HTCAPTION           := 2

; Registered at runtime via RegisterWindowMessage("TaskbarCreated"). Explorer
; broadcasts this when the notification area is (re)created — logon race and
; explorer.exe crash/restart both surface here.
global WM_TASKBARCREATED   := 0

; NOTIFYICONDATAW size = 976 bytes on Windows 10/11 x64.
global NID_SIZE := 976

;------------------------------------------------------------------------------
; State
;------------------------------------------------------------------------------
global Groups           := Map()         ; processName -> { windows: Array, trayUid: Int, hIcon: Int }
global nextTrayUid      := 1             ; monotonic UID allocator
global scriptGuiHwnd    := 0             ; hidden recipient hwnd for Shell_NotifyIcon callbacks
global scriptGui        := 0             ; its Gui: AutoHotkey destroys a hidden one that nothing refers to
global winEventCallback := 0             ; CallbackCreate ptr for OnWinEvent
global hWinEventHook    := 0             ; SetWinEventHook handle

; Velopack update awareness (populated by CheckForUpdateAsync via updater-helper.exe)
global APP_VERSION      := "1.0.41"      ; embedded version, kept in sync with vpk pack --packVersion
; Ahk2Exe: stamp the exe's file + product version from the quoted version on the
; line above (A_PriorLine), so it is not the AutoHotkey base stub's own version.
; Keep this directive directly under APP_VERSION; build.ps1 checks the result.
;@Ahk2Exe-SetVersion %A_PriorLine~U)^.*"(.+)".*$~$1%
; Base tray tooltip; SetTrayIconForUpdateState swaps in an "update available" variant.
global BASE_ICON_TIP := "minimize-to-tray`nWin+Shift+Z sends the window you are using to the tray.`nA middle-click on a title bar sends that window."
global UpdateAvailable  := false         ; true if updater-helper.exe reports a newer release
global UpdateVersion    := ""            ; the new version string from the helper
global UpdateNotes      := ""            ; release notes for UpdateVersion, from updater-helper check
global pulsePhase       := 0.0           ; phase angle for the About dialog's pulsing dot animation
global appImagePath     := ""            ; resolved at script init - source file in dev, %TEMP% in compiled
global appUpdateIconPath := ""           ; the same for the tray icon with the update dot

; Run-on-login state. The in-process global is the source of truth so dev-mode
; toggles persist within a session without writing the registry (raw .ahk
; A_ScriptFullPath isn't directly executable at Windows login). Compiled .exe
; mirrors writes to HKCU\...\Run\<RUN_REG_VALUE>, and the global is seeded from
; the registry at startup so it survives across launches.
global RUN_REG_KEY       := "HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run"
global RUN_REG_VALUE     := "minimize-to-tray"
global RUN_MENU_LABEL    := "&Run on login"
global runOnLoginState   := 0           ; in-process truth; seeded from registry at init
global aboutRunOnLoginCb := 0           ; About-dialog checkbox handle (or 0 when dialog closed)

; Run-as-Administrator state. Independent of Run-on-login; persisted in the app
; registry key so the elevation preference survives across sessions even when the
; scheduled task doesn't exist (Run on login unchecked).
global APP_RUNAS_REG_VALUE := "RunAsAdmin"
global ADMIN_MENU_LABEL    := "Run as &Administrator"
global runAsAdminState     := 0           ; in-process truth; seeded from registry at init
global aboutRunAsAdminCb   := 0           ; About-dialog checkbox handle (or 0 when dialog closed)

; Scheduled task name used for Run-on-login (replaces the HKCU\...\Run registry
; key as of v1.0.8). The task is created/updated/deleted via the COM Task Scheduler
; 2.0 API — no external binary.
global SCHED_TASK_NAME := "minimize-to-tray"

; Light/Dark theme state. Same source-of-truth pattern as Run-on-login: in-process
; global seeded from registry at init, mirrored to registry on toggle when compiled.
global themeState        := "light"     ; "light" | "dark"; seeded in Initialize()
global aboutThemePill    := 0           ; About-dialog theme-toggle pill background (or 0 when closed)
global aboutThemeSun     := 0           ; sun glyph cell inside the pill (or 0 when closed)
global aboutThemeMoon    := 0           ; moon glyph cell inside the pill (or 0 when closed)
global aboutControlRefs  := ""          ; Map(role -> Gui.Control) populated in ShowAbout

; Dialog handles and what belongs to them. They get their first values up here because Initialize()
; can already show a dialog, whose messages reach functions that read them.
global aboutGui          := 0           ; About dialog (or 0 when closed)
global aboutDot          := 0           ; its update-available dot, for the pulse timer (or 0 when there is none)
global pulseTimer        := 0           ; the function that makes the dot pulse (or 0 when it does not run)
global updateGui         := 0           ; the update-notification modal Gui (or 0 when closed)

; App-scoped registry key. Values stored here:
;   FirstRunPending  (REG_DWORD)  v1.0.2: signals "show About on first launch after install"
;   Theme            (REG_SZ)     v1.0.3: "light" | "dark", current theme state
global APP_REG_KEY                 := "HKEY_CURRENT_USER\Software\bilbospocketses\minimize-to-tray"
global FIRST_RUN_PENDING_REG_VALUE := "FirstRunPending"
global APP_THEME_REG_VALUE         := "Theme"

; Hide a NAMED window on request: another program posts this registered message to the stub
; window ("minimize-to-tray-stub") with the window's hwnd in wParam. The stub carries a window
; property of the same name (value 1), so a caller can tell this build handles the message.
global MTT_HIDE_HWND_NAME := "minimize-to-tray.HideHwnd.v1"
global WM_MTT_HIDE_HWND   := 0

; v1.0.7 rescue mode: persistent hidden-window tracking + diagnostic state.
; APP_DATA_DIR is %LOCALAPPDATA%\bilbospocketses\minimize-to-tray\, created in Initialize().
global APP_DATA_DIR        := ""
global HIDDEN_STATE_FILE   := ""
global HIDDEN_STATE_TMP    := ""
global RESCUE_LOG_FILE     := ""
global hiddenRecords       := []   ; hidden-window records (HiddenState_Records)
global hiddenRecordsLoaded := false    ; true once hiddenRecords holds what the state file held
global rescueGui           := 0    ; modal Gui handle while open; 0 otherwise

; v1.0.7 exit flow: default-true so any non-user-initiated exit (logoff, shutdown,
; Velopack update) restores hidden windows for safety. User-initiated Exit
; via the tray menu opens a confirmation dialog that may flip this to false.
global cleanupRestoreOnExit := true
global exitGui              := 0   ; modal Gui handle for the exit confirmation

; Gives the frozen window behind the one Windows shows in its place (see IsStandIn). Microsoft
; does not document it, so it can be missing one day; the tests put a name here that does not exist.
global FROZEN_WINDOW_LOOKUP := "user32\HungWindowFromGhostWindow"

;==============================================================================
; Triggers
;==============================================================================
#+z:: {
    MinimizeFocused()
    KeyWait("z")        ; holding the keys hides one window
}

; v1.0.7 diagnostic hotkey. Dumps the active window's Win32 + DWM state to the
; clipboard so we can characterize windows where WinHide is silently ignored
; (Electron / Chromium with Win11 system backdrops). User runs against the target
; app, then pastes the clipboard contents. No UI feedback - the paste itself is
; the verification. Feeds v1.0.8's Electron-minimize fix design.
^!#z:: {
    DumpActiveWindow()
    KeyWait("z")        ; holding the keys writes the clipboard once
}

; Windows waits 300 ms for an answer about a click. After several late ones it drops the mouse
; hook without a word, and middle-click is dead until a restart.
#HotIfTimeout 200
#HotIf MouseOverTitleBar()
MButton::MinimizeUnderCursor()
#HotIf

;------------------------------------------------------------------------------
; Initialization
;------------------------------------------------------------------------------
; Velopack lifecycle hook handler. Velopack invokes our main exe with
;   --veloapp-install <ver>     first run after install
;   --veloapp-updated <ver>     first run after update
;   --veloapp-obsolete <ver>    last run before being replaced by an update
;   --veloapp-uninstall         last run before uninstall
; The .NET SDK's VelopackApp.Build().Run() handles these automatically, but our
; main exe is native AHK-compiled. We have to do it ourselves: detect any
; --veloapp-* arg and exit cleanly so Velopack's installer doesn't report a
; timeout. On uninstall, remove the scheduled task and wipe app-scoped registry, unless
; another copy of the app still uses them.
ReplaceRunningCopy()
for arg in A_Args {
    if (arg = "--veloapp-install") {
        ; Fresh install: default Run-on-login ON via scheduled task, seed Theme
        ; from the Windows Apps theme, and set a first-run marker so the normal-
        ; launch path that follows will surface the About dialog once (giving the
        ; user a chance to opt out of Run-on-login immediately).
        ; Running Setup again over an install fires this hook too: a stored theme means
        ; the user already has settings, which stay as they are.
        if (ReadRegistryTheme() == "") {
            try MakeLoginTask()
            try RegWrite(ReadWindowsAppsTheme(), "REG_SZ", APP_REG_KEY, APP_THEME_REG_VALUE)
            try RegWrite(1, "REG_DWORD", APP_REG_KEY, FIRST_RUN_PENDING_REG_VALUE)
        }
        ExitApp 0
    }
    if (arg = "--veloapp-uninstall") {
        ShowWindowsBeforeUninstall()
        ; When the task starts another copy that still exists, that copy uses the settings too.
        if (LoginTaskNeedsUpdate(true)) {
            DeleteScheduledTask()
            try RegDeleteKey(APP_REG_KEY)
        }
        try RegDelete(RUN_REG_KEY, RUN_REG_VALUE)
        ExitApp 0
    }
    if (SubStr(arg, 1, 10) = "--veloapp-") {
        ExitApp 0
    }
}

; Dev-only flags for smoke-testing the update-available UI without a real update.
; /devshowdot         - force UpdateAvailable := true at startup so the dot is
;                       present from the first About open. Tests the dot-at-
;                       creation path.
; /devsimulateupdate  - leave UpdateAvailable := false at startup; on the next
;                       CheckForUpdateAsync run (startup +5s, or every About
;                       open via the v1.0.4 timer), short-circuit the helper
;                       call and flip UpdateAvailable. Tests the live-inject
;                       path added in v1.0.5: open About, watch the dot appear.
global DevSimulateUpdate := false
for arg in A_Args {
    if (arg = "/devshowdot") {
        UpdateAvailable := true
        UpdateVersion := "1.0.99-dev"
        UpdateNotes := DevSampleNotes()
    }
    if (arg = "/devsimulateupdate") {
        DevSimulateUpdate := true
    }
}

; --- Tray-icon-loss telemetry + self-heal globals ---
DIAG_LOG_FILE := ""
; AHK v2 built-in tray icon uID on A_ScriptHwnd. Fixed (not discovered): proven to be
; 0x404 for the v2.0.26 runtime via an isolated probe. Kept in a var (not a raw
; literal) only so the startup check can adopt a different uID if a future AHK runtime
; ever moves it - see DiagDiscoverAndStart.
DiagAhkUid := 0x404
DiagLastAhkPresent := -1   ; -1 = unknown (pre-first-probe), 1 = present, 0 = absent
DiagHbCount := 0           ; heartbeat tick counter, for periodic self-heal retry
DiagPendingRecoverReason := ""   ; trigger label for the debounced proactive re-assert
MsgFilterAllowed := ""           ; TaskbarCreated UIPI-filter result (logged by DiagInit)

Initialize()

ReplaceRunningCopy() {
    ; One running copy per install folder: a new start asks the old copy to close, which shows
    ; its hidden windows, and waits until it is gone.
    global APP_DATA_DIR
    static WM_CLOSE := 0x0010
    ; Let a normal (non-elevated) start or uninstall close this copy when it runs elevated.
    if (A_IsAdmin)
        DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd, "UInt", WM_CLOSE, "UInt", 1, "Ptr", 0, "Int")  ; MSGFLT_ALLOW
    Suspend(true)       ; no hotkeys before the old copy is gone; Initialize() turns them on

    ; A Velopack hook has a time limit and nobody to answer a prompt, so it never waits for long.
    isHook := false
    for given in A_Args
        isHook := isHook || SubStr(given, 1, 10) = "--veloapp-"

    ; One new copy at a time, or two that start together would close each other. The lock goes
    ; with the process that holds it.
    ResolveAppDataPaths()
    try DirCreate(APP_DATA_DIR)
    turn := 0, waitingSince := A_TickCount
    while (!turn) {
        try {
            turn := FileOpen(APP_DATA_DIR "\start.lock", "w -rwd")
        } catch OSError as e {
            if (e.Number != 32 || (isHook && A_TickCount - waitingSince > 10000))   ; 32 = held by another copy
                break
            Sleep(50)
        }
    }

    title := WinGetTitle("ahk_id " A_ScriptHwnd)    ; the path of this program
    old := 0
    while (old := DllCall("FindWindowExW", "Ptr", 0, "Ptr", old, "Str", "AutoHotkey", "Str", title, "Ptr")) {
        if (old = A_ScriptHwnd)
            continue
        ; Ask only once: a second request ends the old copy before it has shown every window.
        ; It is refused at once by an elevated copy of a version before 1.0.34.
        asked := DllCall("PostMessageW", "Ptr", old, "UInt", WM_CLOSE, "Ptr", 0, "Ptr", 0)
        waitingSince := A_TickCount
        while (DllCall("IsWindow", "Ptr", old)) {
            Sleep(20)
            if (asked && A_TickCount - waitingSince < 10000)
                continue
            if (isHook)
                break 2
            if (MsgBox("The copy of minimize-to-tray that is already running has not closed. If it runs as administrator, "
                     . "exit it from its tray icon.`n`nKeep waiting? Yes: wait for it to close. No: close this new copy.", "minimize-to-tray", "YesNo Icon!") = "No")
                ExitApp
            asked := true, waitingSince := A_TickCount
        }
        old := 0        ; that window is gone, so search from the start again
        Sleep(100)      ; its process ends a moment later
    }
    if (turn)
        turn.Close()
}

ShowWindowsBeforeUninstall() {
    ; The uninstaller has already killed the running app, so its windows are still hidden and
    ; nothing would be left to bring them back. While a window stays hidden (one of an elevated
    ; program, for example), the list stays too: another copy of the app can still offer it.
    ResolveAppDataPaths()
    allShown := HiddenState_Load()
    for entry in LiveHiddenEntries() {
        if (!ShowHiddenWindow(entry.hwnd))
            allShown := false
    }
    if (allShown)
        try DirDelete(APP_DATA_DIR, true)
}

ResolveAppDataPaths() {
    ; Rescue state + log. Falls back to A_AppData if LOCALAPPDATA is empty (rare but
    ; possible in stripped service-account profiles).
    global APP_DATA_DIR, HIDDEN_STATE_FILE, HIDDEN_STATE_TMP, RESCUE_LOG_FILE
    base := EnvGet("LOCALAPPDATA")
    if (base == "")
        base := A_AppData
    APP_DATA_DIR      := base "\bilbospocketses\minimize-to-tray"
    HIDDEN_STATE_FILE := APP_DATA_DIR "\hidden.json"
    HIDDEN_STATE_TMP  := APP_DATA_DIR "\hidden.json.tmp"
    RESCUE_LOG_FILE   := APP_DATA_DIR "\rescue.log"
}

Initialize() {
    global scriptGui, scriptGuiHwnd, winEventCallback, hWinEventHook

    ; Hidden stub GUI whose hwnd receives Shell_NotifyIcon callback messages.
    ; Never shown. Owns no visible UI. No NoActivate here: the last such word wins, and that
    ; one shows the window. Off the screen it would still get the front, and the keyboard, when
    ; the last other window goes; from an elevated copy no normal program could then move the
    ; pointer or press keys.
    scriptGui := Gui("+ToolWindow -Caption", "minimize-to-tray-stub")
    scriptGui.Show("Hide x-1000 y-1000 w1 h1")
    scriptGuiHwnd := scriptGui.Hwnd

    ; Register handler for tray callback message (WM_TRAYCALLBACK = 0x0401).
    OnMessage(WM_TRAYCALLBACK, OnTrayMessage)
    OnMessage(0x004E, OnCheckboxDrawn)      ; WM_NOTIFY. Not a control's OnNotify: that does not come while the tray menu is open

    ; Register TaskbarCreated so we re-add tray icons when explorer (re)creates
    ; the notification area — covers the logon race (task fires before explorer
    ; is ready) and explorer.exe crash/restart during a session.
    global WM_TASKBARCREATED
    WM_TASKBARCREATED := DllCall("RegisterWindowMessageW", "Str", "TaskbarCreated", "UInt")
    if (WM_TASKBARCREATED)
        OnMessage(WM_TASKBARCREATED, OnTaskbarCreated)

    ; This process runs elevated (to hide/relaunch higher-integrity windows). UIPI would
    ; otherwise DROP the shell's TaskbarCreated re-add broadcast (medium-IL explorer -> our
    ; high-IL process) before OnTaskbarCreated could re-register the tray icons - the prime
    ; suspect for the built-in icon vanishing on a notification-area rebuild and never
    ; coming back. Explicitly allow that one message through the filter on both our
    ; top-level windows. Result is stashed for DiagInit to log (the diag log isn't open yet).
    global MsgFilterAllowed
    if (WM_TASKBARCREATED) {
        okMain := DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd, "UInt", WM_TASKBARCREATED, "UInt", 1, "Ptr", 0, "Int")  ; MSGFLT_ALLOW
        okStub := DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", scriptGuiHwnd, "UInt", WM_TASKBARCREATED, "UInt", 1, "Ptr", 0, "Int")
        MsgFilterAllowed := "main=" (okMain ? 1 : 0) " stub=" (okStub ? 1 : 0)
    }

    ; Hide a NAMED window on request (MTT_HIDE_HWND_NAME, wParam = the hwnd). The hotkey hides
    ; the window that is active when its handler RUNS, so a press deferred behind the Critical
    ; heartbeat can hide the wrong window (the window opened in the meantime); a named request
    ; hides only the window it names. The message is let through the UIPI filter like
    ; TaskbarCreated, so a medium-integrity caller reaches an elevated tray, and the stub carries
    ; the capability property only once the handler is registered.
    global WM_MTT_HIDE_HWND
    WM_MTT_HIDE_HWND := DllCall("RegisterWindowMessageW", "Str", MTT_HIDE_HWND_NAME, "UInt")
    if (WM_MTT_HIDE_HWND) {
        OnMessage(WM_MTT_HIDE_HWND, OnHideHwndRequest)
        DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", scriptGuiHwnd, "UInt", WM_MTT_HIDE_HWND, "UInt", 1, "Ptr", 0, "Int")  ; MSGFLT_ALLOW
        DllCall("user32\SetPropW", "Ptr", scriptGuiHwnd, "Str", MTT_HIDE_HWND_NAME, "Ptr", 1)
    }

    ; Custom app tray icon. When running as compiled .exe, the embedded icon
    ; (set via Ahk2Exe /icon during compile) is already used by default.
    ; When running as raw .ahk source, point to the file in assets/.
    if (!A_IsCompiled) {
        iconPath := A_ScriptDir "\assets\app.ico"
        if (FileExist(iconPath))
            TraySetIcon(iconPath)
    }

    ; Resolve a path to the app PNG (used in the About dialog).
    ; - Raw .ahk: the source file in assets/.
    ; - Compiled .exe: a file in %TEMP%, which FileInstall (Ahk2Exe embeds the file) writes each
    ;   time the image is needed: Windows cleans that folder while the app runs, and an older
    ;   copy may be damaged or of another version. Keep FileInstall first on its line: Ahk2Exe
    ;   skips "try FileInstall(...)" without a word.
    global appImagePath
    if (A_IsCompiled) {
        appImagePath := A_Temp "\minimize-to-tray-app.png"
    } else {
        appImagePath := A_ScriptDir "\assets\app.png"
    }

    ; Badged tray icon (app icon + blue update dot), shown when an update is available.
    global appUpdateIconPath
    if (A_IsCompiled) {
        appUpdateIconPath := A_Temp "\minimize-to-tray-app-update.ico"
    } else {
        appUpdateIconPath := A_ScriptDir "\assets\app-update.ico"
    }
    ; Apply the right tray icon now (covers /devshowdot forcing UpdateAvailable at startup).
    SetTrayIconForUpdateState()

    ResolveAppDataPaths()
    try DirCreate(APP_DATA_DIR)
    try DeleteOldAnswerFiles()

    ; Always-visible app tray icon tooltip (SetTrayIconForUpdateState swaps in an
    ; "update available" variant once an update is found).
    A_IconTip := BASE_ICON_TIP

    A_TrayMenu.Delete()
    A_TrayMenu.Add("&About", ShowAbout)
    A_TrayMenu.Add()
    A_TrayMenu.Add(RUN_MENU_LABEL, ToggleRunOnLoginFromMenu)
    A_TrayMenu.Add(ADMIN_MENU_LABEL, ToggleRunAsAdminFromMenu)
    A_TrayMenu.Add()
    A_TrayMenu.Add("E&xit", ConfirmExitFromMenu)
    A_TrayMenu.Default := "&About"
    A_TrayMenu.ClickCount := 1   ; single left-click on the app tray icon opens About (default item)

    ; Clean up one-shot relaunch task left by a prior de-elevation restart.
    try {
        svc := ComObject("Schedule.Service")
        svc.Connect()
        svc.GetFolder("\").DeleteTask("minimize-to-tray-relaunch", 0)
    }

    if (A_IsCompiled)
        MoveRunValueToLoginTask()

    ; Seed Run-on-login state from the scheduled task and sync UI
    global runOnLoginState
    runOnLoginState := ReadRunOnLoginState()
    UpdateRunOnLoginUI()

    ; Seed Run-as-Administrator state from the registry and sync UI.
    ; If the preference is set but we're not elevated, relaunch with UAC.
    global runAsAdminState
    runAsAdminState := ReadRegistryRunAsAdmin()
    UpdateRunAsAdminUI()
    ; /elevating marks an instance that was already started that way: where Windows grants
    ; no elevation (UAC off, standard account) it would otherwise relaunch itself forever.
    if (runAsAdminState && !A_IsAdmin && A_IsCompiled && !HasArg("/elevating")) {
        try {
            Run('*RunAs "' A_ScriptFullPath '" /elevating' (HasArg("/updatefailed") ? " /updatefailed" : ""))
            ExitApp
        }
    }

    ; Seed theme state. Compiled installs are seeded by --veloapp-install; existing
    ; pre-v1.0.3 users get a one-time seed from the Windows Apps theme on first run.
    global themeState
    themeState := ReadRegistryTheme()
    if (themeState = "") {
        themeState := ReadWindowsAppsTheme()
        if (A_IsCompiled)
            try RegWrite(themeState, "REG_SZ", APP_REG_KEY, APP_THEME_REG_VALUE)
    }

    ; v1.0.7: set process-level dark/light mode preference BEFORE any Gui is created
    ; (RescueOrphanedWindows below may create the rescue dialog). SetPreferredAppMode
    ; affects which theme class new controls receive by default.
    ApplyAppDarkMode(themeState)

    ; v1.0.7: surface any windows orphaned by a prior crashed session.
    RescueOrphanedWindows()

    ; Register destroy hook for orphan cleanup.
    ; No "F" (Fast) option - we want the callback marshaled to AHK's main thread
    ; before we touch Groups / call Shell_NotifyIcon.
    winEventCallback := CallbackCreate(OnWinEvent, , 7)
    hWinEventHook := DllCall("SetWinEventHook"
                              , "UInt", EVENT_OBJECT_DESTROY
                              , "UInt", EVENT_OBJECT_DESTROY
                              , "Ptr",  0
                              , "Ptr",  winEventCallback
                              , "UInt", 0       ; idProcess (0 = all processes)
                              , "UInt", 0       ; idThread
                              , "UInt", WINEVENT_OUTOFCONTEXT
                              , "Ptr")

    ; OnExit cleanup
    OnExit(Cleanup)

    ; From here on a hidden window is recorded, listed and shown again at exit, so hotkeys may
    ; run (ReplaceRunningCopy suspended them).
    Suspend(false)

    ; Schedule an asynchronous Velopack update check 5 seconds after start.
    ; Stub-only until updater-helper.exe is built and packaged with the app.
    SetTimer(CheckForUpdateAsync, -5000)
    ; Background update watcher: re-check every 5 min so the tray update dot + tooltip
    ; appear on their own, without an app restart or opening the About dialog.
    SetTimer(CheckUpdatesPeriodically, 300000)

    ; First-run after a fresh install: the --veloapp-install hook set
    ; FirstRunPending. Pop About so the user sees the Run-on-login default
    ; (now ON) and can opt out immediately. Clear the marker so this only
    ; happens once per install.
    try {
        pending := RegRead(APP_REG_KEY, FIRST_RUN_PENDING_REG_VALUE, 0)
        if (pending) {
            try RegDelete(APP_REG_KEY, FIRST_RUN_PENDING_REG_VALUE)
            SetTimer(ShowAbout, -800)   ; ~800ms after init so the tray icon settles first
        }
    }

    ; --- Tray-icon-loss telemetry + self-heal (see TRAY-ICON-LOSS section) ---
    DiagInit()
    FollowLoginTask()       ; not before: a refusal goes into the log

    ; updater-helper.exe starts the app with this when it could not install the update for which
    ; the app had closed. The reason is in the answer file.
    if (HasArg("/updatefailed")) {
        reason := ""
        try reason := OneLine(ParseHelperResult(FileRead(ApplyAnswerFile(), "UTF-8")).text)
        try FileDelete(ApplyAnswerFile())
        DiagLog("UPDATE failed: it could not be installed, this is still version " APP_VERSION (reason == "" ? "" : ": " reason))
        TrayTip("The update could not be installed. This is still version " APP_VERSION ".", "minimize-to-tray", "Icon!")
    }
}

;==============================================================================
; Run-on-login (scheduled task via COM Task Scheduler 2.0 API)
;==============================================================================
; v1.0.8: Run-on-login is managed via a scheduled task instead of the
; HKCU\...\Run registry key. Both the tray right-click menu item and the
; About-dialog checkbox sync through UpdateRunOnLoginUI() after any toggle.

IsRunOnLoginEnabled() {
    global runOnLoginState
    return runOnLoginState
}

ReadRunOnLoginState(compiled := A_IsCompiled) {
    if (!compiled)
        return 0
    return IsScheduledTaskPresent() ? 1 : 0
}

ReadRegistryTheme() {
    ; Returns "light" | "dark" if the Theme value is present and valid, else "".
    global APP_REG_KEY, APP_THEME_REG_VALUE
    try {
        val := RegRead(APP_REG_KEY, APP_THEME_REG_VALUE)
        if (val = "light" || val = "dark")
            return val
    }
    return ""
}

ReadWindowsAppsTheme() {
    ; Returns "light" | "dark" based on the Windows Apps theme registry value.
    ; Falls back to "light" if AppsUseLightTheme is missing (some imaged installs).
    try {
        v := RegRead("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme")
        return (v = 0) ? "dark" : "light"
    } catch {
        return "light"
    }
}

SetRunOnLogin(enabled, compiled := A_IsCompiled, make := CreateOrUpdateScheduledTask, remove := DeleteScheduledTask) {
    global runOnLoginState
    runOnLoginState := enabled ? 1 : 0
    if (compiled) {
        refused := enabled && !make(IsRunAsAdminEnabled())
        if (!enabled)
            remove(compiled)
        ; Show what Windows actually has, not what was asked for: a task made while running
        ; as administrator cannot be removed by a normal instance, for example. After a refusal
        ; the task that is there starts another copy, or nothing any more.
        actual := ReadRunOnLoginState(compiled)
        if (refused || actual != runOnLoginState) {
            isDead := refused && LoginTaskIsDead()
            runOnLoginState := isDead ? 0 : actual
            NotifyTaskFailed(isDead)
        }
    }
    UpdateRunOnLoginUI()
}

FollowLoginTask(compiled := A_IsCompiled, make := CreateOrUpdateScheduledTask, there := LoginTaskThere, isClick := HasArg("/takelogintask"), isAdmin := A_IsAdmin) {
    ; What becomes of the login task at the start. When it starts a program that is gone and Windows does not let this
    ; copy take it over, nothing starts at login: the switch shows that, and the person is told.
    ; isClick: a click on Run as Administrator has started this copy (RelaunchElevated). Then it also takes this person's
    ; task over from another copy that is still there. After a refusal that copy keeps it, and the person is told.
    ; Another person's task is left alone, whatever it starts.
    global runOnLoginState, runAsAdminState
    if (!compiled || !IsRunOnLoginEnabled())
        return
    task := there()
    if (IsOthersTask(task))
        return
    elevated := runAsAdminState && isAdmin
    isOther := isClick && elevated && task && task.program != "" && task.program != A_ScriptFullPath
    if (!(isOther || LoginTaskNeedsUpdate(elevated, there)) || make(runAsAdminState))
        return
    if (LoginTaskIsDead(there())) {
        runOnLoginState := 0
        UpdateRunOnLoginUI()
        NotifyTaskFailed(true, isAdmin)
    } else if (isOther) {
        NotifyTaskFailed(false, isAdmin)
    }
}

MakeLoginTask(make := CreateOrUpdateScheduledTask, there := LoginTaskThere) {
    ; Makes the login task where nobody has clicked: at the first install, and for an old Run value. Another person's task
    ; is left alone. Returns whether the task was made.
    return !IsOthersTask(there()) && make(0)
}

MoveRunValueToLoginTask(make := CreateOrUpdateScheduledTask, there := LoginTaskThere) {
    ; v1.0.8: migrate Run-on-login from HKCU\...\Run registry key to scheduled task.
    ; If the old registry value exists, create an equivalent task and delete the value. Without the
    ; task the value stays: it still starts the app at login.
    global RUN_REG_KEY, RUN_REG_VALUE
    try {
        val := RegRead(RUN_REG_KEY, RUN_REG_VALUE)
        if (val != "" && MakeLoginTask(make, there))
            try RegDelete(RUN_REG_KEY, RUN_REG_VALUE)
    }
}

UpdateRunOnLoginUI() {
    global RUN_MENU_LABEL, aboutRunOnLoginCb, runOnLoginState
    enabled := runOnLoginState

    ; Sync the tray menu checkmark
    try {
        if (enabled)
            A_TrayMenu.Check(RUN_MENU_LABEL)
        else
            A_TrayMenu.Uncheck(RUN_MENU_LABEL)
    }

    ; Sync the About-dialog checkbox (if open)
    if (aboutRunOnLoginCb && IsObject(aboutRunOnLoginCb)) {
        try aboutRunOnLoginCb.Value := enabled
    }
}

NotifyTaskFailed(isDead := false, isAdmin := A_IsAdmin) {
    ; isDead: the task that stays starts a program that is gone. Run as Administrator then takes it over at the start.
    ; Where that is on and the app still has normal rights, Windows' question got no Yes. It comes again at the next start.
    ; Windows 11 shows four lines of about 37 characters and cuts the rest: what to do has to stand within them.
    isOn := IsRunAsAdminEnabled()
    if (isDead)
        NotifyPerson(isAdmin ? "Run on login does not work: it starts a copy of minimize-to-tray that is no longer there, and Windows did not allow the change."
              : isOn ? "Run on login starts a copy that is gone. To repair it, start minimize-to-tray again and answer Yes to Windows' question."
              : "Run on login starts a copy that is gone. To repair it, turn on Run as Administrator. You can turn that off again afterwards.")
    else
        NotifyPerson("Windows did not allow the Run on login task to be changed."
              . (isAdmin ? "" : isOn ? "`nStart minimize-to-tray again, answer Yes to Windows' question, and change it then."
              : "`nTurn on Run as Administrator, change it, then turn that off again."))
}

NotifyPerson(text) {
    ; A tray notification, which shows 255 characters at the most. The log keeps what was said.
    DiagLog("TOLD " OneLine(text))
    TrayTip(text, "minimize-to-tray", "Icon!")
}

; For the logs alone: the account's name goes before the breaks, or a break behind the folder would look like a longer name.
OneLine(text) => Trim(RegExReplace(WithoutAccountName(text), "\R+", " "))

ToggleRunOnLoginFromMenu(*) {
    SetRunOnLogin(!IsRunOnLoginEnabled())
}


;==============================================================================
; Run as Administrator (registry preference + scheduled task RunLevel)
;==============================================================================
; The elevation preference is stored independently in the app registry key.
; When Run-on-login is also enabled, the scheduled task's RunLevel reflects
; this preference. Toggling elevation ON while non-elevated relaunches the app
; via *RunAs (UAC prompt). Toggling OFF while elevated shows an info dialog.

IsRunAsAdminEnabled() {
    global runAsAdminState
    return runAsAdminState
}

ReadRegistryRunAsAdmin() {
    global APP_REG_KEY, APP_RUNAS_REG_VALUE
    try {
        val := RegRead(APP_REG_KEY, APP_RUNAS_REG_VALUE)
        return (val = 1) ? 1 : 0
    } catch {
        return 0
    }
}

SetRunAsAdmin(enabled, changeTask := true, compiled := A_IsCompiled, make := CreateOrUpdateScheduledTask, there := LoginTaskThere, elevated := A_IsAdmin) {
    ; changeTask: whether the login task follows the setting. It never does when a process with normal rights turns the
    ; setting on: the elevated copy that comes next raises the task, or takes it over, at its start (FollowLoginTask).
    ; Another person's task, which only an elevated copy sees, is left alone.
    global runAsAdminState, APP_REG_KEY, APP_RUNAS_REG_VALUE
    runAsAdminState := enabled ? 1 : 0
    if (compiled) {
        try RegWrite(runAsAdminState, "REG_DWORD", APP_REG_KEY, APP_RUNAS_REG_VALUE)
        if (changeTask && (elevated || !enabled) && IsRunOnLoginEnabled() && !IsOthersTask(there()) && !make(runAsAdminState))
            NotifyTaskFailed(false, elevated)
    }
    UpdateRunAsAdminUI()
}

UpdateRunAsAdminUI() {
    global ADMIN_MENU_LABEL, aboutRunAsAdminCb, runAsAdminState
    enabled := runAsAdminState
    try {
        if (enabled)
            A_TrayMenu.Check(ADMIN_MENU_LABEL)
        else
            A_TrayMenu.Uncheck(ADMIN_MENU_LABEL)
    }
    if (aboutRunAsAdminCb && IsObject(aboutRunAsAdminCb)) {
        try aboutRunAsAdminCb.Value := enabled
    }
}

ToggleRunAsAdminFromMenu(*) {
    HandleRunAsAdminToggle(!IsRunAsAdminEnabled())
}

HandleRunAsAdminToggle(newValue) {
    SetRunAsAdmin(newValue)
    if (newValue && !A_IsAdmin)
        RelaunchElevated()
    else if (!newValue && A_IsAdmin)
        RelaunchNonElevated()
}

HasArg(name) {
    for given in A_Args {
        if (given = name)
            return true
    }
    return false
}

RelaunchElevated(start := Run, compiled := A_IsCompiled, make := CreateOrUpdateScheduledTask) {
    global cleanupRestoreOnExit
    cleanupRestoreOnExit := false
    try {
        start('*RunAs "' A_ScriptFullPath '" /elevating /takelogintask')
        ExitApp
    } catch as e {
        code := A_LastError     ; the error of Run() has Windows' text (Extra), but not its number
        cleanupRestoreOnExit := true
        SetRunAsAdmin(0, false, compiled, make)     ; turning it on has not changed the login task
        if (code == 1223)       ; a No to Windows' question
            return
        DiagLog("ADMIN could not restart as administrator: error " code ", " OneLine(e.Extra))
        NotifyPerson("Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again.")
    }
}

RelaunchNonElevated(start := Run) {
    global cleanupRestoreOnExit
    cleanupRestoreOnExit := false
    try {
        start('explorer.exe "' A_ScriptFullPath '"')
        ExitApp
    } catch as e {
        cleanupRestoreOnExit := true
        SetRunAsAdmin(1)
        DiagLog("ADMIN could not restart with normal rights: " OneLine(e.Extra))
        NotifyPerson("Run as Administrator could not be turned off, because minimize-to-tray could not restart with normal rights. It is still on. Please try again.")
    }
}

;==============================================================================
; Scheduled Task (COM Task Scheduler 2.0 API)
;==============================================================================
; Replaces the HKCU\...\Run registry key for Run-on-login as of v1.0.8.
; The task is a per-user logon trigger pointing at A_ScriptFullPath. RunLevel
; is TASK_RUNLEVEL_HIGHEST when Run as Administrator is enabled, otherwise
; TASK_RUNLEVEL_LUA (standard user).

CreateOrUpdateScheduledTask(elevated := 0, compiled := A_IsCompiled) {
    ; Returns true when the task was registered (or in dev mode, where there is none).
    global SCHED_TASK_NAME
    if (!compiled)
        return true
    ; Only an elevated process may register a HIGHEST task. Otherwise register a normal one:
    ; the app starts at login, sees the preference and asks for elevation itself.
    if (!A_IsAdmin)
        elevated := 0
    try {
        svc := ComObject("Schedule.Service")
        svc.Connect()
        root := svc.GetFolder("\")
        td := svc.NewTask(0)
        td.RegistrationInfo.Description := "Start minimize-to-tray at user logon"
        td.RegistrationInfo.Author := "bilbospocketses"
        td.Principal.LogonType := 3       ; TASK_LOGON_INTERACTIVE_TOKEN
        td.Principal.RunLevel := elevated ? 1 : 0  ; HIGHEST or LUA
        trigger := td.Triggers.Create(9)  ; TASK_TRIGGER_LOGON
        trigger.UserId := UserSid()
        trigger.Enabled := true
        action := td.Actions.Create(0)    ; TASK_ACTION_EXEC
        ; Fire-and-forget: cmd starts the app detached and exits immediately
        ; so the task transitions to Ready instead of staying Running for the
        ; lifetime of the persistent AHK process.
        action.Path := A_WinDir "\System32\cmd.exe"
        action.Arguments := '/c start "" "' . A_ScriptFullPath . '"'
        s := td.Settings
        s.Enabled := true
        s.StartWhenAvailable := true
        s.DisallowStartIfOnBatteries := false
        s.StopIfGoingOnBatteries := false
        s.ExecutionTimeLimit := "PT30S"
        root.RegisterTaskDefinition(SCHED_TASK_NAME, td, 6, "", "", 3)
        return true
    } catch as e
        DiagLog("LOGIN the login task could not be changed: " OneLine(e.Message))
    return false
}

UserSid() {
    ; The account this process runs as, as "S-1-...". Unlike a bare name it cannot be mistaken for
    ; another account's.
    info := Buffer(256, 0)      ; TOKEN_USER. -4 = GetCurrentProcessToken(), which needs no closing
    if (!DllCall("advapi32\GetTokenInformation", "Ptr", -4, "Int", 1, "Ptr", info, "UInt", info.Size, "UInt*", &size := 0))
        throw OSError()
    return SidText(NumGet(info, 0, "Ptr"))
}

SidText(sid) {
    if (!DllCall("advapi32\ConvertSidToStringSidW", "Ptr", sid, "Ptr*", &text := 0))
        throw OSError()
    said := StrGet(text, "UTF-16")
    DllCall("LocalFree", "Ptr", text)
    return said
}

LookupSid(account) {
    sid := Buffer(68), place := Buffer(512)     ; the longest SID there is, and a domain's name
    if (!DllCall("advapi32\LookupAccountNameW", "Ptr", 0, "Str", account, "Ptr", sid, "UInt*", 68, "Ptr", place, "UInt*", 256, "Int*", &kind := 0))
        throw OSError()
    if (kind != 1)              ; SidTypeUser: not a group or a computer of that name
        throw OSError(1332)     ; ERROR_NONE_MAPPED
    return SidText(sid.Ptr)
}

DeleteScheduledTask(compiled := A_IsCompiled) {
    global SCHED_TASK_NAME
    if (!compiled)
        return
    try {
        svc := ComObject("Schedule.Service")
        svc.Connect()
        root := svc.GetFolder("\")
        root.DeleteTask(SCHED_TASK_NAME, 0)
    } catch as e
        DiagLog("LOGIN the login task could not be removed: " OneLine(e.Message))
}

LoginTaskThere() {
    ; The login task that Windows has, or 0 when there is none or Windows does not say.
    global SCHED_TASK_NAME
    try {
        svc := ComObject("Schedule.Service")
        svc.Connect()
        task := svc.GetFolder("\").GetTask(SCHED_TASK_NAME)
        there := { account: RegExMatch(task.Xml, "s)<Principal\b.*?<UserId>([^<]+)", &m) ? m[1] : "", program: "" }     ; account: a SID, or a name
        try there.program := RegExMatch(task.Definition.Actions.Item[1].Arguments, '"([^"]+)"\s*$', &m) ? m[1] : ""
        return there
    }
    return 0
}

IsPersonsTask(task, sid := UserSid()) {
    try return (RegExMatch(task.account, "^S-1-") ? task.account : LookupSid(task.account)) = sid
    return false        ; an account that Windows does not know is another person's
}

IsOthersTask(task) => task && !IsPersonsTask(task)      ; task: 0 when there is none, or when Windows does not say

LoginTaskIsDead(task := LoginTaskThere()) {
    ; Whether it is this person's and starts a program that is gone. With administrator rights the app sees the tasks of
    ; other people, too, and their programs can just be out of this account's sight.
    return task && task.program != "" && !FileExist(task.program) && IsPersonsTask(task)
}

LoginTaskNeedsUpdate(elevated, there := LoginTaskThere) {
    ; The login task belongs to the copy of the app it starts. Without a click this copy takes it over only when
    ; that program no longer exists (a portable build that was moved or replaced) and the task is this
    ; person's, and raises its own task to elevated once it runs elevated itself. A task that names no
    ; program has to be this person's, too.
    task := there()
    if (task && task.program != "" && task.program != A_ScriptFullPath)
        return LoginTaskIsDead(task)
    return elevated && (!task || task.program != "" || IsPersonsTask(task))
}

IsScheduledTaskPresent() {
    global SCHED_TASK_NAME
    try {
        svc := ComObject("Schedule.Service")
        svc.Connect()
        root := svc.GetFolder("\")
        root.GetTask(SCHED_TASK_NAME)
        return true
    } catch {
        return false
    }
}

;==============================================================================
; Light/Dark theme - palette + live apply
;==============================================================================
GetThemePalette(name) {
    if (name = "dark") {
        return {
            bg:           "1F1F1F",
            title:        "F2F2F2",
            version:      "A0A0A0",
            shortcut:     "F2F2F2",
            italic:       "B8B8B8",
            url:          "4DA3FF",
            checkbox:     "F2F2F2",
            checkbox2:    "F2F2F2",
            okButton:     "F2F2F2",
            toggleSunOn:  "D9A300",    ; gold sun when light is the active mode (unused here)
            toggleMoonOn: "9CC2FF",    ; moonlight blue when dark is the active mode
            toggleOff:    "6A6A6A",    ; greyed-out inactive glyph
            togglePillOnBg:  "3F3F3F", ; active half of the pill (lighter)
            togglePillOffBg: "262626", ; inactive half of the pill (darker)
            text:         "F2F2F2",    ; v1.0.7: rescue dialog body text
            buttonBg:     "2D2D2D",    ; v1.0.7: owner-drawn button fill (normal)
            buttonFg:     "F2F2F2",    ; v1.0.7: owner-drawn button text
            buttonBorder: "4D4D4D",    ; v1.0.7: owner-drawn button border
            buttonHover:  "383838",    ; v1.0.7: owner-drawn button fill (hover, deferred)
            buttonPressed:"252525",    ; v1.0.7: owner-drawn button fill (pressed)
            buttonDefault:"4DA3FF",    ; v1.0.7: default-pushbutton accent border
            headerBg:     "2D2D2D",    ; v1.0.7: ListView header background
            headerFg:     "F2F2F2",    ; v1.0.7: ListView header text
            focusRing:    "4DA3FF",    ; v1.0.7: focus-ring inside owner-drawn controls
            gridLine:     "5A5A5A"     ; v1.0.7: rescue header grid separators (tuned to match LV body grid in dark mode)
        }
    }
    return {
        bg:           "FFFFFF",
        title:        "000000",
        version:      "707070",
        shortcut:     "000000",
        italic:       "606060",
        url:          "0066CC",
        checkbox:     "000000",
        checkbox2:    "000000",
        okButton:     "000000",
        toggleSunOn:  "D9A300",        ; gold sun when light is the active mode
        toggleMoonOn: "9CC2FF",        ; moonlight blue when dark is the active mode (unused here)
        toggleOff:    "909090",        ; greyed-out inactive glyph (dark enough to read on the darker inactive half)
        togglePillOnBg:  "EFEFEF",     ; active half of the pill (lighter)
        togglePillOffBg: "D3D3D3",     ; inactive half of the pill (darker)
        text:         "000000",
        buttonBg:     "FDFDFD",
        buttonFg:     "000000",
        buttonBorder: "D1D1D1",
        buttonHover:  "F5F5F5",
        buttonPressed:"E6E6E6",
        buttonDefault:"0078D4",
        headerBg:     "F0F0F0",
        headerFg:     "000000",
        focusRing:    "0078D4",
        gridLine:     "BFBFBF"        ; matches LV body grid in light mode
    }
}

ApplyThemeToAbout() {
    ; Live re-style of the About dialog. No-op when the dialog isn't open.
    global aboutGui, aboutControlRefs, aboutThemePill, aboutThemeSun, aboutThemeMoon, themeState
    if (!aboutGui || !IsObject(aboutGui))
        return

    pal := GetThemePalette(themeState)
    try aboutGui.BackColor := pal.bg

    if (IsObject(aboutControlRefs)) {
        for role, ctrl in aboutControlRefs {
            if (!IsObject(ctrl))
                continue
            color := pal.%role%
            if (color != "") {
                try ctrl.Opt("c" color)
                try ctrl.Redraw()
            }
        }
    }

    ; Repaint the theme-toggle pill bitmap for the new theme: the ACTIVE
    ; mode's half gets the lighter fill + colored glyph (gold sun / moonlight
    ; moon), the inactive half the darker fill + greyed glyph. The overlay
    ; sun/moon Text controls are empty click targets - nothing to tint.
    if (IsObject(aboutThemePill))
        try RenderThemePill(aboutThemePill, themeState)

    ; Tell DWM to draw the OS title bar in the matching theme. Without this the
    ; title bar stays Light even when the app body goes Dark. Attribute 20 =
    ; DWMWA_USE_IMMERSIVE_DARK_MODE, supported on Win10 19041+ and all Win11.
    SetAboutTitleBarDark(themeState = "dark")

    ; v1.0.7: uxtheme dark-mode private API - theme native controls (OK button,
    ; Run-on-login checkbox, ListView if any) via SetWindowTheme("DarkMode_Explorer").
    ApplyDarkModeToGui(aboutGui, themeState)

    ; Force a top-level repaint so the BackColor change is visible immediately
    try aboutGui.Show("NoActivate")
}

SetAboutTitleBarDark(isDark) {
    global aboutGui
    if (!aboutGui || !IsObject(aboutGui))
        return
    val := isDark ? 1 : 0
    try DllCall("dwmapi\DwmSetWindowAttribute"
        , "Ptr",  aboutGui.Hwnd
        , "UInt", 20             ; DWMWA_USE_IMMERSIVE_DARK_MODE
        , "Int*", val
        , "UInt", 4)             ; sizeof(BOOL)
}

ToggleTheme(*) {
    global themeState, APP_REG_KEY, APP_THEME_REG_VALUE
    themeState := (themeState = "light") ? "dark" : "light"
    if (A_IsCompiled) {
        try RegWrite(themeState, "REG_SZ", APP_REG_KEY, APP_THEME_REG_VALUE)
    }
    ; Update process-level preferred app mode for any new windows / controls.
    ApplyAppDarkMode(themeState)
    ; Each of these does nothing while its dialog is closed.
    ApplyThemeToAbout()
    ApplyThemeToUpdateDialog()
    ApplyThemeToRescue()
    ApplyThemeToExitDialog()
}

SetTheme(target, *) {
    ; Segmented-control semantics for the pill's per-glyph clicks: clicking the
    ; already-active mode is a no-op; clicking the inactive one switches to it.
    global themeState
    if (themeState != target)
        ToggleTheme()
}

;==============================================================================
; About menu - custom Gui with pulsing blue update-available dot
;==============================================================================
EnsureGdiplus() {
    ; One-time GDI+ startup for the process. The token is intentionally never
    ; released - GDI+ lives for the app's lifetime.
    static token := 0
    if (token)
        return
    input := Buffer(24, 0)          ; GdiplusStartupInput (x64 layout)
    NumPut("UInt", 1, input, 0)     ; GdiplusVersion = 1
    DllCall("gdiplus\GdiplusStartup", "Ptr*", &token, "Ptr", input, "Ptr", 0)
}

RenderThemePill(pillCtrl, themeName) {
    ; Redraw the About theme pill into an in-memory GDI+ bitmap and hand it to
    ; the Picture control. Drawn at the control's PHYSICAL pixel size
    ; (GetWindowRect), so the rounded silhouette stays correct at any DPI
    ; scale. Window-region clipping (SetWindowRgn) is NOT usable for this:
    ; the region registers (GetWindowRgn confirms it) but Win11's composited
    ; rendering ignores it when painting these child controls, which is why
    ; the v1.0.30 pill drew as a square box. The bitmap's corners are filled
    ; with the dialog's background color, so the pill reads as a rounded,
    ; anti-aliased capsule: the ACTIVE mode's half gets the lighter fill +
    ; colored glyph (gold sun / moonlight moon), the inactive half the darker
    ; fill + greyed glyph, split 50/50 with each glyph centered in its half.
    EnsureGdiplus()
    pal := GetThemePalette(themeName)

    rect := Buffer(16, 0)
    DllCall("user32\GetWindowRect", "Ptr", pillCtrl.Hwnd, "Ptr", rect)
    w := NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
    h := NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")
    if (w <= 0 || h <= 0)
        return
    argb := (hex) => 0xFF000000 | Integer("0x" hex)

    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", w, "Int", h, "Int", 0
        , "Int", 0x26200A, "Ptr", 0, "Ptr*", &pBmp := 0)                    ; PixelFormat32bppARGB
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pBmp, "Ptr*", &gfx := 0)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", gfx, "Int", 4)           ; AntiAlias
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", gfx, "Int", 4)       ; grayscale AA (no ClearType fringing on the bitmap)
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", gfx, "UInt", argb(pal.bg))  ; corners blend into the dialog

    ; Rounded-pill path: corner diameter = pill height = semicircular ends.
    d := h
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path := 0)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", 0, "Float", 0, "Float", d, "Float", d, "Float", 180, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", w - d, "Float", 0, "Float", d, "Float", d, "Float", 270, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", w - d, "Float", h - d, "Float", d, "Float", d, "Float", 0, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", 0, "Float", h - d, "Float", d, "Float", d, "Float", 90, "Float", 90)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)

    ; Inactive fill across the whole pill, then re-fill the active half with
    ; the lighter color, clipped to its side of the 50/50 split.
    halfW := w / 2
    activeX := (themeName = "light") ? 0 : halfW
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb(pal.togglePillOffBg), "Ptr*", &brOff := 0)
    DllCall("gdiplus\GdipFillPath", "Ptr", gfx, "Ptr", brOff, "Ptr", path)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb(pal.togglePillOnBg), "Ptr*", &brOn := 0)
    DllCall("gdiplus\GdipSetClipRect", "Ptr", gfx, "Float", activeX, "Float", 0, "Float", halfW, "Float", h, "Int", 0)
    DllCall("gdiplus\GdipFillPath", "Ptr", gfx, "Ptr", brOn, "Ptr", path)
    DllCall("gdiplus\GdipResetClip", "Ptr", gfx)

    ; Glyphs: sun centered in the left half, moon centered in the right half
    ; (15pt bold Segoe UI Symbol at the current DPI, same visual size as the
    ; old s15 text cells; both glyphs are monochrome so both are tintable).
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "Str", "Segoe UI Symbol", "Ptr", 0, "Ptr*", &fam := 0)
    fontPx := 15 * A_ScreenDPI / 72.0
    DllCall("gdiplus\GdipCreateFont", "Ptr", fam, "Float", fontPx, "Int", 1, "Int", 2, "Ptr*", &font := 0)  ; 1 = bold, 2 = UnitPixel
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", &fmt := 0)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", 1)       ; center horizontally
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)   ; center vertically
    sunColor  := (themeName = "light") ? pal.toggleSunOn  : pal.toggleOff
    moonColor := (themeName = "dark")  ? pal.toggleMoonOn : pal.toggleOff
    rc := Buffer(16, 0)
    for glyph in [{chr: Chr(0x2600), color: sunColor, x: 0.0}, {chr: Chr(0x263E), color: moonColor, x: halfW}] {
        NumPut("Float", glyph.x, rc, 0), NumPut("Float", 0, rc, 4)
        NumPut("Float", halfW, rc, 8), NumPut("Float", h, rc, 12)
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb(glyph.color), "Ptr*", &brTxt := 0)
        DllCall("gdiplus\GdipDrawString", "Ptr", gfx, "Str", glyph.chr, "Int", -1, "Ptr", font, "Ptr", rc, "Ptr", fmt, "Ptr", brTxt)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", brTxt)
    }

    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", pBmp, "Ptr*", &hbmp := 0, "UInt", argb(pal.bg))
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fmt)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", font)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", fam)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brOn)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brOff)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gfx)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pBmp)

    pillCtrl.Value := "HBITMAP:" hbmp    ; the control takes ownership of the handle
}

ShowAbout(*) {
    global aboutGui, aboutDot, pulseTimer, APP_VERSION, UpdateAvailable, UpdateVersion
    global aboutThemePill, aboutThemeSun, aboutThemeMoon, aboutControlRefs, themeState

    ; If a previous About is still showing, just bring it forward.
    if (aboutGui && IsObject(aboutGui)) {
        try {
            aboutGui.Show()
            return
        }
    }

    aboutControlRefs := Map()
    aboutGui := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "About minimize-to-tray")
    ; MarginX is small here only so AutoSize doesn't pad the dot (the rightmost
    ; control) far from the dialog's right edge. All other controls use explicit
    ; x = 28 so their visual left/right padding is unaffected by this.
    aboutGui.MarginX := 15
    aboutGui.MarginY := 20
    aboutGui.BackColor := "FFFFFF"

    contentW := 440   ; inner content width; outer width = contentW + 2 * MarginX

    ; ---- Title row "cell": image | title+version, centered as a group ----
    ; The image+text pair is treated as a single horizontally-centered unit in the
    ; dialog so the image doesn't hug the left edge while the title floats in the
    ; middle (which read as "off center" visually). Image is a single cell spanning
    ; two text rows; title row 1 and version row 2 share a narrow text band right
    ; after the image, each line centered within that band.
    imgSize    := 96
    imgY       := 24
    textBlockW := 220                                  ; narrow band keeps text tight to image
    imgGap     := 20                                   ; horizontal gap between image and text

    groupW     := imgSize + imgGap + textBlockW        ; 336 total group width
    imgX       := 28 + (contentW - groupW) // 2        ; center the group in contentW
    imgCenterY := imgY + imgSize // 2                  ; vertical anchor for title text
    textStartX := imgX + imgSize + imgGap

    ; Title + version block - combined height ~36px, centered on imgCenterY (72).
    titleY := imgCenterY - 19   ; tuned so title baseline + version sit centered

    ; App image (now horizontally centered with the title block as one group)
    if (A_IsCompiled)
        try
            FileInstall("assets\app.png", appImagePath, true)
    if (FileExist(appImagePath))
        try aboutGui.Add("Picture", Format("x{1} y{2} w{3} h{3}", imgX, imgY, imgSize), appImagePath)   ; throws for a damaged file

    aboutGui.SetFont("s16 Bold c000000", "Segoe UI")
    aboutControlRefs["title"] := aboutGui.Add("Text", Format("x{1} y{2} w{3} Center", textStartX, titleY, textBlockW), "minimize-to-tray")

    aboutGui.SetFont("s9 Norm c707070", "Segoe UI")
    aboutControlRefs["version"] := aboutGui.Add("Text", Format("x{1} y+4 w{2} Center", textStartX, textBlockW), "v" APP_VERSION)

    ; Top-right corner controls. Layout (left -> right):
    ;   [optional update dot]  [theme-toggle pill]
    ; The pill is ALWAYS present: a rounded box split 50/50 into a sun half and
    ; a moon half. The ACTIVE mode's half gets the lighter fill + colored
    ; glyph; the inactive half gets the darker fill + greyed glyph (tints
    ; applied by ApplyThemeToAbout). The update dot is only created when an
    ; update is available, and sits 12px to the left of the pill.
    iconW    := 32                           ; update-dot cell width (unchanged)
    rightEdge := 28 + contentW
    pillW    := 60
    pillH    := 28
    halfW    := pillW // 2                   ; 50/50 split: sun left, moon right
    pillX    := rightEdge + 20 - pillW       ; keep the old cluster's right edge
    pillY    := 8                            ; centers on y22, matching the dot's h36 at y4

    ; Update dot first (if applicable), so the visual left-to-right order matches.
    if (UpdateAvailable) {
        dotX := pillX - iconW - 12           ; 12px gap to the left of the pill
        dotY := 4
        aboutGui.SetFont("s22 Bold cBlue", "Segoe UI Symbol")
        aboutDot := aboutGui.Add("Text", Format("x{1} y{2} w{3} h36 Center", dotX, dotY, iconW), Chr(9679))
        aboutDot.OnEvent("Click", OnClickUpdateDot)
        pulseTimer := PulseDot
        SetTimer(pulseTimer, 40)
    }

    ; The pill is three controls: a Picture holding the fully-rendered pill
    ; bitmap (rounded silhouette, split fills, glyphs - see RenderThemePill;
    ; clicking it toggles) under two empty transparent Text overlays that act
    ; as the per-half click targets and hover-tooltip handles. Sun is the
    ; left half, moon the right.
    aboutThemePill := aboutGui.Add("Picture", Format("x{1} y{2} w{3} h{4}", pillX, pillY, pillW, pillH))
    aboutThemePill.OnEvent("Click", ToggleTheme)
    aboutThemeSun  := aboutGui.Add("Text", Format("x{1} y{2} w{3} h{4} BackgroundTrans", pillX, pillY, halfW, pillH))
    aboutThemeSun.OnEvent("Click", SetTheme.Bind("light"))
    aboutThemeMoon := aboutGui.Add("Text", Format("x{1} y{2} w{3} h{4} BackgroundTrans", pillX + halfW, pillY, pillW - halfW, pillH))
    aboutThemeMoon.OnEvent("Click", SetTheme.Bind("dark"))

    ; Single polling routine for both the dot and theme-icon hover tooltips.
    SetTimer(UpdateAboutHoverTooltips, 100)

    ; ---- Shortcut block ----
    ; Bumped down ~20px from the previous layout (request: more breathing room between
    ; the image/title cell and the shortcut block). Uses an absolute Y so the position
    ; is decoupled from the version control's y+N flow.
    shortcutY := imgY + imgSize + 24   ; image bottom + 24px breathing gap
    aboutGui.SetFont("s11 Norm c000000", "Segoe UI")
    aboutControlRefs["shortcut"] := aboutGui.Add("Text", Format("x28 y{1} w{2} Center", shortcutY, contentW),
                 "Win+Shift+Z sends the window you are using to the tray.")

    aboutGui.SetFont("s10 Italic c606060", "Segoe UI")
    aboutControlRefs["italic"] := aboutGui.Add("Text", Format("x28 y+8 w{1} Center", contentW),
                 "A middle-click on a title bar sends that window.")

    ; ---- Settings checkboxes (centered pair above the URL) ----
    ; AHK Checkbox with `w 440 Center` pins the box to the LEFT of a 440px-wide
    ; control and only centers the label - the box+label combo looks split.
    ; Instead: add at a placeholder x with no explicit width (auto-sizes to label),
    ; measure the actual width, then Move to a calculated centered x. This puts
    ; the box directly to the left of its label as a tight unit.
    global aboutRunOnLoginCb, aboutRunAsAdminCb
    aboutGui.SetFont("s10 Norm c000000", "Segoe UI")

    aboutRunOnLoginCb := aboutGui.Add("Checkbox", "x28 y+20", "Run on login")
    aboutRunOnLoginCb.Value := IsRunOnLoginEnabled()
    aboutRunOnLoginCb.GetPos(, &cbY, &cbW, )
    aboutRunOnLoginCb.Move(28 + (contentW - cbW) // 2, cbY)
    aboutControlRefs["checkbox"] := aboutRunOnLoginCb

    aboutRunAsAdminCb := aboutGui.Add("Checkbox", "x28 y+8", "Run as Administrator")
    aboutRunAsAdminCb.Value := IsRunAsAdminEnabled()
    aboutRunAsAdminCb.GetPos(, &cbY2, &cbW2, )
    aboutRunAsAdminCb.Move(28 + (contentW - cbW2) // 2, cbY2)
    aboutControlRefs["checkbox2"] := aboutRunAsAdminCb

    ; ---- Footer (clickable URL + OK) ----
    ; URL styled as a link (blue + underline). Click opens in default browser.
    githubUrl := "https://github.com/bilbospocketses/minimize-to-tray"
    aboutGui.SetFont("s9 Norm c0066CC Underline", "Segoe UI")
    urlCtrl := aboutGui.Add("Text", Format("x28 y+12 w{1} Center", contentW), githubUrl)
    urlCtrl.OnEvent("Click", (*) => Run(githubUrl))
    aboutControlRefs["url"] := urlCtrl

    okX := 28 + (contentW - 96) // 2
    aboutGui.SetFont("s9 Norm c000000", "Segoe UI")
    okBtn := aboutGui.Add("Button", Format("x{1} y+12 w96 h28 Default", okX), "OK")
    okBtn.OnEvent("Click", (*) => ApplyAboutAndClose())
    aboutControlRefs["okButton"] := okBtn

    aboutGui.OnEvent("Close",  (*) => CloseAbout())
    aboutGui.OnEvent("Escape", (*) => CloseAbout())

    ; Initial theme paint - applies background + per-control colors before show.
    ApplyThemeToAbout()

    aboutGui.Show("AutoSize Center")

    ; Fire an update check on every About-open (in addition to the 5s-after-init
    ; check from Initialize). SetTimer with -1 schedules the check on the next
    ; message-loop tick so the dialog renders first - no perceived hitch.
    ; If the check finds an update, UpdateAvailable flips and the blue dot will
    ; appear on the NEXT About open. Live-injecting the dot into a currently-
    ; open dialog is deliberately out of scope for v1.0.4.
    SetTimer(CheckForUpdateAsync, -1)
}

ApplyAboutAndClose(setLogin := SetRunOnLogin, setAdmin := SetRunAsAdmin) {
    global aboutRunOnLoginCb, aboutRunAsAdminCb
    pendingLogin := (aboutRunOnLoginCb && IsObject(aboutRunOnLoginCb)) ? aboutRunOnLoginCb.Value : IsRunOnLoginEnabled()
    pendingAdmin := (aboutRunAsAdminCb && IsObject(aboutRunAsAdminCb)) ? aboutRunAsAdminCb.Value : IsRunAsAdminEnabled()
    CloseAbout()
    loginChanged := (pendingLogin != IsRunOnLoginEnabled())
    adminChanged := (pendingAdmin != IsRunAsAdminEnabled())
    if (loginChanged)
        setLogin(pendingLogin)
    ; After a refused "off" stop here: a restart as administrator would renew the task that the person wants to be gone.
    ; After a refused "on" go on: that restart is the repair (FollowLoginTask).
    if (!pendingLogin && IsRunOnLoginEnabled())
        return
    if (adminChanged)
        setAdmin(pendingAdmin)
    if (adminChanged) {
        if (pendingAdmin && !A_IsAdmin)
            RelaunchElevated()
        else if (!pendingAdmin && A_IsAdmin)
            RelaunchNonElevated()
    }
}

CloseAbout() {
    global aboutGui, aboutDot, pulseTimer, aboutRunOnLoginCb, aboutRunAsAdminCb
    global aboutThemePill, aboutThemeSun, aboutThemeMoon, aboutControlRefs
    if (pulseTimer) {
        SetTimer(pulseTimer, 0)
        pulseTimer := 0
    }
    SetTimer(UpdateAboutHoverTooltips, 0)
    ToolTip()    ; dismiss any lingering hover tooltip
    if (aboutGui && IsObject(aboutGui)) {
        try aboutGui.Destroy()
    }
    aboutGui := 0
    aboutDot := 0
    aboutRunOnLoginCb := 0
    aboutRunAsAdminCb := 0
    aboutThemePill := 0
    aboutThemeSun := 0
    aboutThemeMoon := 0
    aboutControlRefs := ""
}

ThemeHalfTip(half) {
    ; Each half of the pill selects its own mode, so the one already on does nothing.
    global themeState
    name := (half = "light") ? "Light" : "Dark"
    return (themeState = half) ? name " theme (on)" : "Switch to " name " theme"
}

UpdateAboutHoverTooltips() {
    ; Single polling routine for all About-dialog hover tooltips. Tracks which
    ; control (if any) the cursor is over; shows the matching tooltip; dismisses
    ; on leave. Used by both the update dot and the theme-toggle pill - AHK Text
    ; controls don't fire MouseEnter events, so we sample MouseGetPos at 100ms.
    global aboutGui, aboutDot, aboutThemePill, aboutThemeSun, aboutThemeMoon
    global UpdateAvailable, UpdateVersion, themeState
    static showing := ""   ; "" | "dot" | the theme half's tooltip text

    if (!aboutGui || !IsObject(aboutGui)) {
        if (showing != "") {
            ToolTip()
            showing := ""
        }
        return
    }

    ctrlHwnd := 0
    try {
        MouseGetPos(, , , &ctrlHwnd, 2)
    } catch {
        ctrlHwnd := 0
    }

    target := ""
    if (UpdateAvailable && IsObject(aboutDot) && ctrlHwnd == aboutDot.Hwnd) {
        target := "dot"
    } else if (IsObject(aboutThemeSun) && ctrlHwnd == aboutThemeSun.Hwnd) {
        target := ThemeHalfTip("light")
    } else if (IsObject(aboutThemeMoon) && ctrlHwnd == aboutThemeMoon.Hwnd) {
        target := ThemeHalfTip("dark")
    }

    if (target = showing)
        return

    if (target = "dot") {
        ToolTip(
            "Update available: v" UpdateVersion "`n"
          . "Click to download and install.`n`n"
          . "minimize-to-tray`n"
          . "Win+Shift+Z sends the window you are using to the tray.`n"
          . "A middle-click on a title bar sends that window."
        )
    } else if (target != "") {
        ToolTip(target)
    } else {
        ToolTip()
    }
    showing := target
}

PulseDot() {
    global aboutDot, pulsePhase
    if (!aboutDot || !IsObject(aboutDot))
        return

    pulsePhase += 0.18  ; ~1.4 Hz pulse at 40ms tick
    if (pulsePhase > 6.2832)
        pulsePhase -= 6.2832

    ; Sine wave eased to (0.35, 1.0) brightness range
    t := (Sin(pulsePhase) + 1) / 2          ; 0..1
    intensity := 0.35 + 0.65 * t            ; 0.35..1.0

    ; Lerp between a dim blue (#0a3a8a) and a bright blue (#3b82f6)
    r := Round(10  + (59  - 10)  * intensity)
    g := Round(58  + (130 - 58)  * intensity)
    b := Round(138 + (246 - 138) * intensity)
    color := Format("{:02X}{:02X}{:02X}", r, g, b)

    try aboutDot.Opt("c" color)
    try aboutDot.Redraw()
}

OnClickUpdateDot(*) {
    global UpdateAvailable
    if (!UpdateAvailable)
        return
    ; v1.0.21: open the notes dialog instead of updating silently. The actual
    ; Velopack apply now runs from the dialog's "Update now" (UpdateNowFromDialog).
    ShowUpdateDialog()
}

;------------------------------------------------------------------------------
; Velopack update check (async, fire-and-forget)
;------------------------------------------------------------------------------
; 5-min background watcher -> CheckForUpdateAsync. A thin wrapper so it gets its own
; timer identity, separate from the one-shot startup check on CheckForUpdateAsync.
CheckUpdatesPeriodically() {
    CheckForUpdateAsync()
}

CheckForUpdateAsync() {
    global UpdateAvailable, UpdateVersion, UpdateNotes, DevSimulateUpdate

    ; Once an update is already known, skip re-checking: opening About no longer
    ; re-runs a check, and the 5-min watcher stops making redundant network calls
    ; (the tray dot + tooltip are already showing).
    if (UpdateAvailable)
        return

    ; Dev short-circuit: /devsimulateupdate flag bypasses the helper entirely and
    ; flips UpdateAvailable + seeds sample notes + AddUpdateDotToAbout. Smoke test
    ; for the live-inject path AND the update dialog. The "!UpdateAvailable" guard
    ; prevents repeated triggers once flipped (this fires from multiple call sites).
    if (DevSimulateUpdate && !UpdateAvailable) {
        UpdateAvailable := true
        UpdateVersion := "1.0.99-dev"
        UpdateNotes := DevSampleNotes()
        AddUpdateDotToAbout()
        SetTrayIconForUpdateState()
        return
    }

    ; Only check when running as compiled exe inside a Velopack install
    if (!A_IsCompiled)
        return
    RunUpdateHelper("check", "", OnUpdateChecked)
}

RunUpdateHelper(command, extraArgs, onDone) {
    ; Run updater-helper.exe without waiting for it. onDone gets { status, version, text } once
    ; it has exited (the statuses are listed at the top of updater-helper/Program.cs). Waiting
    ; here instead would freeze every hotkey, tray click and middle-click for as long as the
    ; network takes. Returns false when the helper is missing or will not start; the log says why.
    ; A command that is still running is not started again: its answer serves this request too.
    global APP_DATA_DIR
    static running := Map()
    helperPath := A_ScriptDir "\updater-helper.exe"
    if (running.Has(command))
        return true
    if (!FileExist(helperPath)) {
        DiagLog("UPDATE-" StrUpper(command) " failed: updater-helper.exe is not there")
        return false
    }
    resultFile := APP_DATA_DIR "\update-" command "-" ProcessExist() ".txt"     ; another copy of the app has its own
    try DirCreate(APP_DATA_DIR)     ; uninstalling another copy of the app removes it
    try FileDelete(resultFile)
    try
        Run(Format('"{1}" {2} "{3}" {4}', helperPath, command, resultFile, extraArgs), , "Hide", &pid)
    catch as e {
        DiagLog("UPDATE-" StrUpper(command) " failed: updater-helper.exe did not start: " OneLine(e.Extra))
        return false
    }
    running[command] := true
    SetTimer(Poll, 250)
    return true

    Poll() {
        if (ProcessExist(pid))
            return
        SetTimer(, 0)
        running.Delete(command)
        raw := ""
        try raw := FileRead(resultFile, "UTF-8")
        try FileDelete(resultFile)
        onDone(ParseHelperResult(raw))
    }
}

DeleteOldAnswerFiles() {
    ; An app that closes while its helper runs leaves the answer behind. A younger file can belong
    ; to a check that another copy of the app is making now.
    global APP_DATA_DIR
    Loop Files APP_DATA_DIR "\update-*.txt" {
        if (DateDiff(A_Now, A_LoopFileTimeModified, "Days") >= 1)
            try FileDelete(A_LoopFileFullPath)
    }
}

ParseHelperResult(raw) {
    ; Line 1 = status, line 2 = version, the rest = release notes or an error message.
    parts := StrSplit(StrReplace(raw, "`r`n", "`n"), "`n", , 3)
    return { status:  (parts.Length >= 1 && parts[1] != "") ? parts[1] : "error"
           , version: (parts.Length >= 2) ? parts[2] : ""
           , text:    (parts.Length >= 3) ? Trim(parts[3], " `t`n") : "" }
}

OnUpdateChecked(result) {
    global UpdateAvailable, UpdateVersion, UpdateNotes
    if (result.status != "ok" && result.status != "none")
        DiagLog("UPDATE-CHECK failed: " (result.text != "" ? OneLine(result.text) : "no answer from the helper"))
    if (UpdateAvailable || result.status != "ok" || result.version == "" || result.version = APP_VERSION)
        return
    UpdateAvailable := true
    UpdateVersion := result.version
    UpdateNotes := result.text
    ; v1.0.5: if About is currently open, inject the dot live so the user
    ; sees it without having to close + reopen the dialog.
    AddUpdateDotToAbout()
    SetTrayIconForUpdateState()
}

AddUpdateDotToAbout() {
    ; Live-inject the pulsing blue update dot into an already-open About dialog.
    ; No-op if About isn't open, the dot already exists, or the theme-toggle pill
    ; (which anchors the dot's position) is missing. The hover-tooltip polling
    ; routine picks up the new dot automatically because it re-resolves
    ; aboutDot.Hwnd on every tick.
    global aboutGui, aboutDot, aboutThemePill, pulseTimer
    if (!aboutGui || !IsObject(aboutGui))
        return
    if (aboutDot && IsObject(aboutDot))
        return
    if (!aboutThemePill || !IsObject(aboutThemePill))
        return

    iconW := 32
    aboutThemePill.GetPos(&tX, &tY, , )
    dotX := tX - iconW - 12     ; 12px gap to the left of the pill
    dotY := tY - 4              ; pill sits at y8; the h36 dot cell starts at y4 to share its center

    aboutGui.SetFont("s22 Bold cBlue", "Segoe UI Symbol")
    aboutDot := aboutGui.Add("Text", Format("x{1} y{2} w{3} h36 Center", dotX, dotY, iconW), Chr(9679))
    aboutDot.OnEvent("Click", OnClickUpdateDot)
    pulseTimer := PulseDot
    SetTimer(pulseTimer, 40)
}

;==============================================================================
; Update-available notes dialog
;==============================================================================
; Clicking the pulsing dot opens this themed modal instead of updating silently.
; It shows the new version + its release notes (raw text, scrollable) and only
; runs the Velopack update when the user clicks "Update now". Structure + theming
; mirror the exit-confirmation dialog (ApplyThemeToExitDialog): BackColor + text
; colors + inline DWM dark title bar + ApplyDarkModeToGui for native controls.

NormalizeToCRLF(s) {
    ; Win32 Edit controls render line breaks only on CRLF. NotesMarkdown may arrive
    ; with bare LF (or already-CRLF). Collapse to LF, then expand to CRLF, so we
    ; never emit CR-CR-LF.
    return StrReplace(StrReplace(s, "`r`n", "`n"), "`n", "`r`n")
}

DevSampleNotes() {
    ; Multi-line sample so /devshowdot + /devsimulateupdate can exercise the dialog
    ; (scrolling, wrapping, theming) without a real release.
    return "### Added`n"
         . "- Update notification dialog: clicking the blue dot now shows what an update contains before installing.`n"
         . "`n"
         . "### Changed`n"
         . "- build.ps1 embeds the CHANGELOG section as Velopack release notes.`n"
         . "- updater-helper check now returns the version and its notes.`n"
         . "`n"
         . "### Notes`n"
         . "- This is sample text shown only under /devshowdot or /devsimulateupdate, long enough to demonstrate vertical scrolling and word wrapping inside the read-only notes box."
}

ShowUpdateDialog() {
    global updateGui, UpdateVersion, UpdateNotes, themeState

    ; Already open (double-click race) -> bring it forward.
    if (IsObject(updateGui)) {
        try updateGui.Show()
        return
    }

    ; Others may ask for these while the dialog is built, so updateGui gets it with them.
    dialog := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "Update available")
        , dialog.txtTitle := 0, dialog.txtWhat := 0, dialog.edNotes := 0, updateGui := dialog
    updateGui.OnEvent("Close",  (*) => CloseUpdateDialog())
    updateGui.OnEvent("Escape", (*) => CloseUpdateDialog())
    updateGui.MarginX := 18
    updateGui.MarginY := 16

    ; Header: app name + new version.
    updateGui.SetFont("s13 Bold", "Segoe UI")
    txtTitle := updateGui.AddText("xm w440", "minimize-to-tray  v" UpdateVersion)

    updateGui.SetFont("s10 Norm", "Segoe UI")
    txtWhat := updateGui.AddText("xm w440", "What's new:")

    ; Notes: read-only, multi-line (r14 rows), vertically scrollable. Win32 Edit
    ; needs CRLF; normalize first. Empty -> friendly fallback.
    notesText := (Trim(UpdateNotes) != "") ? NormalizeToCRLF(UpdateNotes) : "(No release notes provided.)"
    updateGui.SetFont("s9 Norm", "Consolas")
    edNotes := updateGui.Add("Edit", "xm w440 r14 ReadOnly VScroll", notesText)

    ; Buttons: Update now (default) + Later.
    updateGui.SetFont("s10 Norm", "Segoe UI")
    btnUpdate := updateGui.AddButton("xm w150 h32 Default", "&Update now")
    btnUpdate.OnEvent("Click", (*) => UpdateNowFromDialog())
    btnLater := updateGui.AddButton("x+10 yp w110 h32", "&Later")
    btnLater.OnEvent("Click", (*) => CloseUpdateDialog())

    ; Stash control refs on the Gui object (same pattern as the exit dialog).
    updateGui.txtTitle  := txtTitle
    updateGui.txtWhat   := txtWhat
    updateGui.edNotes   := edNotes
    updateGui.btnUpdate := btnUpdate
    updateGui.btnLater  := btnLater

    ApplyThemeToUpdateDialog()

    updateGui.Show("AutoSize Center")

    ; The read-only notes Edit grabs initial focus and auto-selects all its text
    ; (a full blue highlight that survives close/reopen). Clear the selection (caret
    ; to the top) and move focus to the default button, so the notes render clean
    ; and Enter maps to "Update now".
    try PostMessage(0x00B1, 0, 0, edNotes)   ; EM_SETSEL(0,0): deselect, caret to start
    try btnUpdate.Focus()
}

ApplyThemeToUpdateDialog() {
    global updateGui, themeState
    if (!IsObject(updateGui))
        return
    pal := GetThemePalette(themeState)
    try updateGui.BackColor := pal.bg
    if (IsObject(updateGui.txtTitle))
        try updateGui.txtTitle.Opt("c" pal.title)
    if (IsObject(updateGui.txtWhat))
        try updateGui.txtWhat.Opt("c" pal.text)

    ; Notes box: theme its interior to match. In dark mode use the button-fill
    ; shade for subtle contrast against the dialog background; light mode stays
    ; white-on-black. (If a read-only Edit ignores the background on some Win10
    ; builds, the text stays readable regardless -- verified in the dark smoke.)
    if (IsObject(updateGui.edNotes)) {
        editBg := (themeState = "dark") ? pal.buttonBg : "FFFFFF"
        try updateGui.edNotes.Opt("Background" editBg " c" pal.text)
    }

    ; DWM dark title bar (attribute 20 = DWMWA_USE_IMMERSIVE_DARK_MODE).
    val := (themeState = "dark") ? 1 : 0
    try DllCall("dwmapi\DwmSetWindowAttribute"
        , "Ptr",  updateGui.Hwnd
        , "UInt", 20
        , "Int*", val
        , "UInt", 4)

    ; uxtheme dark-mode private API: theme native controls (Edit border/scrollbar,
    ; buttons) with DarkMode_Explorer in dark, Explorer in light.
    ApplyDarkModeToGui(updateGui, themeState)
}

CloseUpdateDialog() {
    global updateGui
    if (IsObject(updateGui)) {
        try updateGui.Destroy()
    }
    updateGui := 0
}

UpdateNowFromDialog() {
    ; Download first, with the app still running: a failure then costs nothing but a message.
    ; Only a finished download makes the app exit, for the helper to install it and restart us.
    global updateGui, UpdateVersion
    if (!RunUpdateHelper("download", '"' UpdateVersion '"', OnUpdateDownloaded)) {
        MsgBox("The update helper could not be started:`n" A_ScriptDir "\updater-helper.exe"
             , "minimize-to-tray", "IconX Owner" updateGui.Hwnd)
        return
    }
    updateGui.installWanted := true
    updateGui.btnUpdate.Text := "Downloading..."
    updateGui.btnUpdate.Enabled := false
}

OnUpdateDownloaded(result) {
    global updateGui, UpdateVersion, UpdateNotes
    if (!IsObject(updateGui) || !updateGui.HasProp("installWanted"))
        return      ; closed with Later while downloading: do not restart the app unasked
    if (result.status == "ok") {
        try
            StartInstalling()
        catch as e {
            UpdateFailed("The update was downloaded, but could not be installed.", e.Message (e.Extra == "" ? "" : "`n`nWindows says: " Trim(e.Extra, " `t`r`n")))
            return
        }
        ExitApp()
    }
    if (result.status == "newer") {
        ; Never install a release whose notes the user has not seen.
        UpdateVersion := result.version
        UpdateNotes := result.text
        CloseUpdateDialog()
        ShowUpdateDialog()
        MsgBox("Version " UpdateVersion " came out in the meantime. Its release notes are shown now."
             , "minimize-to-tray", "Iconi Owner" updateGui.Hwnd)
        return
    }
    UpdateFailed("The update could not be downloaded."
               , result.status == "none" ? "This release is no longer available."
               : result.text != "" ? result.text : "The update helper ended without an answer.")
}

StartInstalling() {
    ; The helper waits until this program has ended. When it cannot install the update, it writes the reason into the answer file.
    try FileDelete(ApplyAnswerFile())
    Run(Format('"{1}" apply {2} "{3}"', A_ScriptDir "\updater-helper.exe", ProcessExist(), ApplyAnswerFile()), , "Hide")
}

; One name for every start: the copy that reads it is another process than the one that asked.
ApplyAnswerFile() => APP_DATA_DIR "\update-apply.txt"

UpdateFailed(what, why) {
    global updateGui
    DiagLog("UPDATE failed: " OneLine(what " " why))
    updateGui.btnUpdate.Text := "&Update now"
    updateGui.btnUpdate.Enabled := true
    MsgBox(what " minimize-to-tray keeps running as it is.`n`n" why
         , "minimize-to-tray", "Icon! Owner" updateGui.Hwnd)
}

;==============================================================================
; Triggers - handlers
;==============================================================================
MinimizeFocused() {
    ; WinGetID("A") throws when no window is active; GetForegroundWindow returns 0.
    hwnd := DllCall("GetForegroundWindow", "Ptr")
    if (hwnd)
        HideAndStash(hwnd)
}

OnHideHwndRequest(wParam, lParam, msg, hwnd) {
    ; A named hide request (see Initialize): wParam is the window. It is validated here, then
    ; hidden on a thread of its own (SetTimer), so a caller is never held and only THIS window is
    ; hidden. Returns 1 when accepted, 0 when refused (a posting caller does not see either; it
    ; checks the window itself).
    target := wParam
    refusal := HideRequestRefusal(target)
    if (refusal != "") {
        DiagLog("HIDE-HWND refused hwnd=" target ": " refusal)
        return 0
    }
    DiagLog("HIDE-HWND request hwnd=" target)
    SetTimer(() => HideAndStash(target), -1)
    return 1
}

HideRequestRefusal(target) {
    ; Why a window is not hidden, or "" when it may be: only a live, visible, top-level window
    ; of another process, and never the shell's desktop or taskbar. Applies to every trigger.
    if (!target || !DllCall("IsWindow", "Ptr", target))
        return "not a window"
    if (DllCall("GetAncestor", "Ptr", target, "UInt", 2, "Ptr") != target)   ; GA_ROOT
        return "not a top-level window"
    if (!DllCall("IsWindowVisible", "Ptr", target))
        return "not visible"
    pid := 0
    DllCall("GetWindowThreadProcessId", "Ptr", target, "UInt*", &pid)
    if (pid = DllCall("GetCurrentProcessId", "UInt"))
        return "a window of minimize-to-tray itself"
    cls := ""
    try cls := WinGetClass("ahk_id " target)
    if (cls = "Progman" || cls = "WorkerW" || cls = "Shell_TrayWnd" || cls = "Shell_SecondaryTrayWnd")
        return "a shell window (" cls ")"
    return ""
}

MouseOverTitleBar() {
    ; The cursor is on a title bar when the window right under it says so (the empty title bar of
    ; File Explorer is a child window) or when the top window does (in Settings a child window
    ; that says no lies over the title bar). A child that answers "transparent" passes the
    ; question to its parent. On true, the window to hide is the Last Found Window, which
    ; AutoHotkey hands to the hotkey.
    global HTCAPTION
    static HTTRANSPARENT := -1, GA_PARENT := 1, WS_CAPTION := 0xC00000

    MouseGetPos(, , &top, &hwnd, 3)     ; 3 = the child window itself, by its handle
    if (!top)
        return false
    deadline := A_TickCount + 150       ; for all questions together; below #HotIfTimeout
    while (hwnd && hwnd != top) {
        answer := HitTest(hwnd, deadline)
        if (answer == "")
            return false
        if (answer == HTCAPTION) {
            ; A child with a complete title bar of its own is a document window inside the program
            ; (MDI): the click is the program's. The bars above are children without one.
            if ((DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt") & WS_CAPTION) == WS_CAPTION)
                return false
            return WinExist("ahk_id " RootOf(top)) != 0
        }
        if (answer != HTTRANSPARENT)
            break
        hwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", GA_PARENT, "Ptr")
    }
    if (HitTest(top, deadline) != HTCAPTION)
        return false
    ; Windows Terminal's top window calls everything a title bar, its text and its tabs too. The
    ; empty part of its tab bar is a child window, and a separate title bar is outside the client area.
    cls := ""
    try cls := WinGetClass("ahk_id " top)
    if (cls == "CASCADIA_HOSTING_WINDOW_CLASS" && CursorInClientArea(top))
        return false
    return WinExist("ahk_id " RootOf(top)) != 0
}

RootOf(hwnd) {
    ; A window put inside another one without being marked as its child is a top window for
    ; MouseGetPos. The one to hide is the outermost.
    root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")   ; GA_ROOT
    return root ? root : hwnd
}

HitTest(hwnd, deadline) {
    ; What the window calls the spot under the cursor (HTCAPTION, HTCLIENT, ...), or "" when it
    ; does not answer in time.
    global WM_NCHITTEST

    ; WM_NCHITTEST takes SCREEN coordinates, as the target window itself sees them.
    ; MouseGetPos is not usable for that: it reports positions relative to the ACTIVE
    ; window's client area by default. Reading the cursor under the target's own DPI
    ; awareness keeps the point right on monitors with different scaling.
    pt := Buffer(8, 0)
    prev := UseScalingOf(hwnd)
    ok := DllCall("GetCursorPos", "Ptr", pt)
    RestoreScaling(prev)
    timeLeft := deadline - A_TickCount
    if (!ok || timeLeft <= 0)
        return ""
    x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")

    lParam := ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    answer := AskWindow(hwnd, WM_NCHITTEST, lParam, timeLeft)
    return answer == "" ? "" : answer << 32 >> 32       ; a 32-bit program's -1 arrives as 0xFFFFFFFF
}

AskWindow(hwnd, msg, lParam, limit, &late := false) {
    ; What a window answers to a message, or "" when it does not within limit ms. late: whether the
    ; time ran out; otherwise the window is gone, or Windows refused the question.
    ; SMTO_BLOCK keeps everything else waiting meanwhile. Without it, as in AutoHotkey's own
    ; SendMessage(), Windows lets in messages from other programs and the word of every window that
    ; closes on the desktop, and starts the whole time again after each: the wait can go on forever.
    static SMTO_BLOCK := 1, SMTO_ABORTIFHUNG := 2, ERROR_TIMEOUT := 1460
    answer := 0
    A_LastError := 0        ; Windows does not set it for every refusal, and DllCall() hands on the old one
    ok := DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", msg, "Ptr", 0, "Ptr", lParam
        , "UInt", SMTO_BLOCK | SMTO_ABORTIFHUNG, "UInt", limit, "Ptr*", &answer, "Ptr")
    late := !ok && A_LastError == ERROR_TIMEOUT
    return ok ? answer : ""
}

CursorInClientArea(hwnd) {
    pt := Buffer(8, 0), area := Buffer(16, 0)
    prev := UseScalingOf(hwnd)
    ok := DllCall("GetCursorPos", "Ptr", pt)
       && DllCall("ScreenToClient", "Ptr", hwnd, "Ptr", pt)
       && DllCall("GetClientRect", "Ptr", hwnd, "Ptr", area)
    RestoreScaling(prev)
    x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
    return ok && x >= 0 && y >= 0 && x < NumGet(area, 8, "Int") && y < NumGet(area, 12, "Int")
}

UseScalingOf(hwnd) {
    ; Screen positions are the ones the window itself sees, until RestoreScaling() gets what this
    ; returned.
    ctx := DllCall("GetWindowDpiAwarenessContext", "Ptr", hwnd, "Ptr")
    return ctx ? DllCall("SetThreadDpiAwarenessContext", "Ptr", ctx, "Ptr") : 0
}

RestoreScaling(prev) {
    if (prev)
        DllCall("SetThreadDpiAwarenessContext", "Ptr", prev, "Ptr")
}

MinimizeUnderCursor() {
    ; The window MouseOverTitleBar() found. The cursor may be over another one by now.
    if (hwnd := WinExist())
        HideAndStash(hwnd)
}

DumpActiveWindow() {
    ; v1.0.7 diagnostic. Snapshots the active window's Win32 + DWM state to the
    ; clipboard. Designed to characterize windows where WinHide is silently
    ; ignored (Electron / Chromium with Win11 system backdrops). User paste the
    ; clipboard contents into a chat / issue / file so we can design v1.0.8.
    hwnd := DllCall("GetForegroundWindow", "Ptr")
    if (!hwnd) {
        A_Clipboard := "minimize-to-tray diagnostic: no active window"
        return
    }

    ; Basic window identity.
    cls   := ""
    title := ""
    pid   := 0
    try cls   := WinGetClass("ahk_id " hwnd)
    try title := WinGetTitle("ahk_id " hwnd)
    try pid   := WinGetPID("ahk_id " hwnd)

    procName := ""
    procPath := ""
    try procName := WinGetProcessName("ahk_id " hwnd)
    try procPath := WinGetProcessPath("ahk_id " hwnd)

    ; Win32 styles via GetWindowLongW. GWL_STYLE = -16, GWL_EXSTYLE = -20.
    style   := DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt")
    exStyle := DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -20, "UInt")

    ; Ancestor / owner chain. GA_ROOTOWNER = 3.
    rootOwner := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 3, "Ptr")

    ; Window rect (screen coords).
    rect := Buffer(16, 0)
    DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect)
    rectL := NumGet(rect,  0, "Int")
    rectT := NumGet(rect,  4, "Int")
    rectR := NumGet(rect,  8, "Int")
    rectB := NumGet(rect, 12, "Int")

    ; DWM cloak state. DWMWA_CLOAKED = 14. Values: 0=none, 1=DWM_CLOAKED_APP,
    ; 2=DWM_CLOAKED_SHELL, 4=DWM_CLOAKED_INHERITED.
    cloaked := 0
    cloakStr := "<query failed>"
    try {
        cloakBuf := Buffer(4, 0)
        hr := DllCall("dwmapi\DwmGetWindowAttribute"
            , "Ptr",  hwnd
            , "UInt", 14
            , "Ptr",  cloakBuf
            , "UInt", 4)
        if (hr = 0) {
            cloaked := NumGet(cloakBuf, 0, "UInt")
            cloakStr := (cloaked = 0) ? "0 (not cloaked)"
                      : (cloaked = 1) ? "1 (DWM_CLOAKED_APP)"
                      : (cloaked = 2) ? "2 (DWM_CLOAKED_SHELL)"
                      : (cloaked = 4) ? "4 (DWM_CLOAKED_INHERITED)"
                      : cloaked
        }
    }

    ; DWMWA_SYSTEMBACKDROP_TYPE = 38 (Win11 22H2+). 0=auto, 1=none, 2=mainwindow
    ; (Mica), 3=transient (acrylic), 4=tabbedwindow (Mica Alt). Fails on Win10 +
    ; pre-22H2 Win11 - reported as "<unsupported>" in that case.
    backdropStr := "<unsupported on this Windows build>"
    try {
        bdBuf := Buffer(4, 0)
        hr := DllCall("dwmapi\DwmGetWindowAttribute"
            , "Ptr",  hwnd
            , "UInt", 38
            , "Ptr",  bdBuf
            , "UInt", 4)
        if (hr = 0) {
            bd := NumGet(bdBuf, 0, "UInt")
            backdropStr := (bd = 0) ? "0 (auto)"
                         : (bd = 1) ? "1 (none)"
                         : (bd = 2) ? "2 (mainwindow / Mica)"
                         : (bd = 3) ? "3 (transient / Acrylic)"
                         : (bd = 4) ? "4 (tabbedwindow / Mica Alt)"
                         : bd
        }
    }

    ; Build the dump.
    out := "minimize-to-tray diagnostic`r`n"
         . "==========================================`r`n"
         . "Captured:        " IsoUtc(A_NowUTC) "`r`n"
         . "App version:     " APP_VERSION "`r`n"
         . "OS:              " A_OSVersion "`r`n"
         . "`r`n"
         . "HWND:            0x" Format("{:X}", hwnd) "`r`n"
         . "Class:           " cls "`r`n"
         . "Title:           " title "`r`n"
         . "Process:         " procName " (PID " pid ")`r`n"
         . "Path:            " procPath "`r`n"
         . "`r`n"
         . "Window rect:     (" rectL "," rectT ")-(" rectR "," rectB ")"
         . " [w=" (rectR - rectL) " h=" (rectB - rectT) "]`r`n"
         . "GWL_STYLE:       0x" Format("{:08X}", style) "`r`n"
         . "GWL_EXSTYLE:     0x" Format("{:08X}", exStyle) "`r`n"
         . "GA_ROOTOWNER:    0x" Format("{:X}", rootOwner)
            . ((rootOwner = hwnd) ? " (self)" : "") "`r`n"
         . "DWMWA_CLOAKED:   " cloakStr "`r`n"
         . "DWMWA_BACKDROP:  " backdropStr "`r`n"

    A_Clipboard := out
}

;==============================================================================
; Core flow
;==============================================================================
HideAndStash(hwnd) {
    if (standIn := IsStandIn(hwnd, &frozen)) {
        DiagLog("HIDE hwnd=" hwnd " is what Windows shows for the frozen window hwnd=" frozen)
        if (frozen)
            hwnd := frozen
    }
    refusal := HideRequestRefusal(hwnd)
    if (refusal != "") {
        DiagLog("HIDE refused hwnd=" hwnd ": " refusal)
        return
    }
    try {
        if (standIn && !frozen)
            throw Error("Windows does not say which window is frozen")
        pid      := WinGetPID("ahk_id " hwnd)
        procPath := ProcessGetPath(pid)
        ownerPid := AppPid(hwnd, pid)
        procName := ProcessGetName(ownerPid)
        appPath  := ProcessGetPath(ownerPid)
    } catch as e {
        ; The window is gone, or Windows does not let us look at its program.
        DiagLog("HIDE failed hwnd=" hwnd ": " e.Message)
        if (DllCall("IsWindow", "Ptr", hwnd))
            NotifyBlocked(standIn ? "That program" : "another program", "hide", standIn)
        return
    }
    title := ""
    try title := WinGetTitle("ahk_id " hwnd)

    ; WinHide would wait until the program responds again, and hotkeys and tray icons with it.
    if (NotResponding(hwnd)) {
        NotifyBlocked(procName, "hide", true)
        return
    }

    ; Register in tray group system (creates group + icon if first window of this type)
    if (!RegisterTrayGroup(hwnd, procName, appPath))
        return  ; ShellNotifyAdd failed twice, error already shown

    ; Persist the hide BEFORE hiding, so that a crash from here on leaves a record the next
    ; session can rescue the window from (it ignores records of windows still visible). When
    ; the write fails, only the next save brings the record to the file.
    HiddenState_Append({ hwnd: hwnd, pid: pid, procName: procName, procPath: procPath
                       , appPath: appPath, title: title })

    try WinHide("ahk_id " hwnd)
    if (HwndToGroup(hwnd) == "") {
        ; Restored from the tray, or closed, between the steps above: no tray entry any more.
        if (ShowHiddenWindow(hwnd))
            HiddenState_Remove(hwnd)
        return
    }
    if (DllCall("IsWindow", "Ptr", hwnd) && DllCall("IsWindowVisible", "Ptr", hwnd)) {
        ; Windows did not let us hide it. Leave no tray entry for a window still on screen.
        UntrackWindow(hwnd)
        NotifyBlocked(procName, "hide")
        return
    }
    if (!DllCall("IsWindow", "Ptr", hwnd))
        UntrackWindow(hwnd)     ; closed while being hidden
    else
        GiveFrontAway(hwnd)
    UpdateGroupTooltip(procName)
}

GiveFrontAway(hwnd, desktop := DllCall("GetShellWindow", "Ptr")) {
    ; Windows leaves a hidden window in front, and the keyboard with it: what the user types would
    ; go to a program nobody sees. The next window gets the front, as after a normal minimize, or
    ; the desktop when there is none or it does not take it.
    if (!InFrontButHidden(hwnd))
        return
    asked := ""
    ; WinActivate does not get the front away from a program that froze a moment ago.
    AskWindow(hwnd, 0, 0, 200, &late)           ; WM_NULL
    for target in [NextWindow(hwnd), desktop] {
        if (!target || !InFrontButHidden(hwnd))
            continue
        asked .= (asked == "" ? "" : ", then ") . (A_Index = 1 ? "the next window hwnd=" : "the desktop hwnd=") . target
        ; For a frozen desktop WinActivate would wait without an end, or do nothing. One that is only
        ; slow needs it: after a middle click Windows refuses a plain SetForegroundWindow. NextWindow()
        ; has asked the other one already.
        if (A_Index = 2 && !late)
            late := NotResponding(target)
        if (late)
            DllCall("SetForegroundWindow", "Ptr", target)
        else
            try WinActivate("ahk_id " target)
        since := A_TickCount
        while (InFrontButHidden(hwnd) && A_TickCount - since < 200)
            Sleep(10)
    }
    DiagLog("FRONT the hidden window hwnd=" hwnd " was in front; asked: " (asked == "" ? "nobody" : asked)
        . "; in front afterwards hwnd=" DllCall("GetForegroundWindow", "Ptr"))
}

InFrontButHidden(hwnd) => DllCall("GetForegroundWindow", "Ptr") == hwnd && !DllCall("IsWindowVisible", "Ptr", hwnd)

NextWindow(hwnd) {
    ; The first window behind the hidden one that the user can see and work in, in Windows' own order.
    ; When there is none, the first one from the top: a window that is always on top comes last. 0 when
    ; there is none at all, and when the program of the one found does not answer: WinActivate would
    ; wait for it, without an end.
    static GWL_EXSTYLE := -20, WS_EX_TOOLWINDOW := 0x80, WS_EX_NOACTIVATE := 0x08000000, DWMWA_CLOAKED := 14
    windows := WinGetList()     ; from the top down, hidden ones too: DetectHiddenWindows is on
    place := 0                  ; stays 0 when the hidden window was closed meanwhile
    for i, other in windows {
        if (other = hwnd)
            place := i
    }
    Loop windows.Length {
        next := windows[Mod(place + A_Index - 1, windows.Length) + 1]
        cloaked := 0, cls := ""
        ; Not to work in: a menu or a tooltip in a window of its own, as Explorer has them (this class),
        ; a window that does not want the front, such as an on-screen keyboard (WS_EX_NOACTIVATE), and a
        ; disabled one: a dialog of its program has locked it, and only the dialog takes keys.
        try cls := WinGetClass("ahk_id " next)
        if (next = hwnd || HideRequestRefusal(next) != "" || DllCall("IsIconic", "Ptr", next)
            || cls == "Xaml_WindowedPopupClass" || !DllCall("IsWindowEnabled", "Ptr", next)
            || DllCall("GetWindowLongW", "Ptr", next, "Int", GWL_EXSTYLE, "UInt") & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE))
            continue
        DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", next, "UInt", DWMWA_CLOAKED, "UInt*", &cloaked, "UInt", 4)
        if (cloaked)            ; on another virtual desktop, or a Store app that waits in the background
            continue
        if (DllCall("IsHungAppWindow", "Ptr", next))
            return 0
        AskWindow(next, 0, 0, 200, &late)       ; WM_NULL
        return late ? 0 : next
    }
    return 0
}

IsStandIn(hwnd, &frozen := 0) {
    ; Once a program has been frozen for 5 seconds, Windows covers its window with one of its own:
    ; the same place and title, class "Ghost", made by dwm.exe. That one gets the focus, so the
    ; hotkey means it. The middle button does not: Windows keeps clicks on it from this app.
    ; Windows does not let us look at its program. frozen is the window behind it, or 0 when
    ; Windows does not say. A program may call a class of its own "Ghost" too: no frozen window is
    ; behind that one, and it is not dwm.exe's.
    global FROZEN_WINDOW_LOOKUP
    frozen := 0, cls := "", pid := 0
    try cls := WinGetClass("ahk_id " hwnd)
    if (cls !== "Ghost")
        return false
    try frozen := DllCall(FROZEN_WINDOW_LOOKUP, "Ptr", hwnd, "Ptr")
    if (frozen)
        return true
    DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &pid)
    return ListedProcessName(pid) = "dwm.exe"
}

ListedProcessName(pid) {
    ; The name in Windows' list of processes. ProcessGetName() has to open the process, which
    ; Windows refuses for some of its own. "" when it is not there.
    name := "", entry := Buffer(568, 0)         ; PROCESSENTRY32W (x64)
    NumPut("UInt", entry.Size, entry)
    list := DllCall("CreateToolhelp32Snapshot", "UInt", 2, "UInt", 0, "Ptr")    ; TH32CS_SNAPPROCESS
    if (list == -1)
        return ""
    more := DllCall("Process32FirstW", "Ptr", list, "Ptr", entry)
    while (more && name == "") {
        if (NumGet(entry, 8, "UInt") == pid)
            name := StrGet(entry.Ptr + 44)
        more := DllCall("Process32NextW", "Ptr", list, "Ptr", entry)
    }
    DllCall("CloseHandle", "Ptr", list)
    return name
}

AppPid(hwnd, pid) {
    ; The process a window belongs to as far as the user is concerned. Every Store app's frame
    ; window belongs to ApplicationFrameHost.exe; the app itself owns the CoreWindow inside.
    if (WinGetClass("ahk_id " hwnd) != "ApplicationFrameWindow")
        return pid
    core := DllCall("FindWindowExW", "Ptr", hwnd, "Ptr", 0, "Str", "Windows.UI.Core.CoreWindow", "Ptr", 0, "Ptr")
    corePid := 0
    if (core)
        DllCall("GetWindowThreadProcessId", "Ptr", core, "UInt*", &corePid)
    return corePid ? corePid : pid
}

NotResponding(hwnd) {
    ; Whether the window's program is frozen. Windows itself only says so after 5 seconds.
    if (DllCall("IsHungAppWindow", "Ptr", hwnd))
        return true
    AskWindow(hwnd, 0, 0, 2000, &late)      ; WM_NULL
    ; No answer for another reason: the window is gone, or Windows refused the question, at once for
    ; an elevated program and for one that counts as frozen since just now. Only the last is a yes.
    return late || DllCall("IsHungAppWindow", "Ptr", hwnd) != 0
}

ShowHiddenWindow(hwnd, &hung := false) {
    ; Returns true when the window is on screen again or no longer exists, false when it is
    ; still hidden (Windows blocks a non-elevated process from showing an elevated window).
    ; hung is true when it is still hidden because its program does not respond: WinShow would
    ; wait for that, so the window is only told to come back once it does.
    hung := false
    if (!DllCall("IsWindow", "Ptr", hwnd))
        return true
    if (hung := NotResponding(hwnd))
        DllCall("ShowWindowAsync", "Ptr", hwnd, "Int", 5)   ; SW_SHOW
    else
        try WinShow("ahk_id " hwnd)
    return !DllCall("IsWindow", "Ptr", hwnd) || DllCall("IsWindowVisible", "Ptr", hwnd) != 0
}

NotifyBlocked(procName, what, hung := false) {
    ; Tell the user why nothing happened. A tray notification, so it never blocks.
    if (hung) {
        text := procName . (what = "show"
              ? " is not responding. Its window will come back when the app responds again."
              : " is not responding, so its window cannot be hidden now.")
        LogRescue(text)
    } else {
        text := "Windows did not allow minimize-to-tray to " what " a window of " procName "."
              . (A_IsAdmin ? "" : "`nIf that app runs as administrator, turn on Run as Administrator in this icon's menu.")
        LogRescue("Windows refused to " what " a window of " procName)
    }
    TrayTip(text, "minimize-to-tray", "Icon!")
}

UntrackWindow(hwnd) {
    ; The one place a window leaves the tray: its group entry, its state-file record, and
    ; the tray icon once the group is empty. Critical, because a window's destroy event can
    ; interrupt any other thread that is walking or editing the same group.
    global Groups
    prevCritical := Critical("On")
    procName := HwndToGroup(hwnd)
    if (procName != "") {
        windows := Groups[procName].windows
        i := windows.Length
        while (i >= 1) {
            if (windows[i] == hwnd)
                windows.RemoveAt(i)
            i--
        }
        if (windows.Length == 0)
            DestroyGroup(procName)
        else
            UpdateGroupTooltip(procName)
    }
    HiddenState_Remove(hwnd)
    Critical(prevCritical)
}

RestoreWindow(procName, hwnd, &hung := false) {
    ; Bring one tracked window back. A window that stays hidden keeps its tray entry and
    ; its record, so it is never lost. hung: as in ShowHiddenWindow().
    if (!ShowHiddenWindow(hwnd, &hung))
        return false
    UntrackWindow(hwnd)
    ; First the simple way: WinActivate skips it because of #WinActivateForce, and its own way fails
    ; when the program in front froze a moment ago.
    DllCall("SetForegroundWindow", "Ptr", hwnd)
    try WinActivate("ahk_id " hwnd)
    return true
}

RegisterTrayGroup(hwnd, procName, exePath) {
    ; Shared private helper used by HideAndStash and StashAlreadyHidden.
    ; Adds hwnd to the procName group (creating + registering tray icon if needed).
    ; Returns true on success, false if Shell_NotifyIcon registration failed.
    global Groups, nextTrayUid, scriptGuiHwnd

    ; Critical: two hides at once must not create two icons for one app.
    prevCritical := Critical("On")
    ok := true
    if (Groups.Has(procName)) {
        ; A window we already track (its app showed it again) moves to the top.
        windows := Groups[procName].windows
        for i, h in windows {
            if (h == hwnd) {
                windows.RemoveAt(i)
                break
            }
        }
        windows.Push(hwnd)
    } else {
        ; First window of this type - create new group + new tray icon
        hIcon := GetExeIcon(exePath)
        if (!hIcon)
            hIcon := DllCall("LoadIconW", "Ptr", 0, "Ptr", 32512, "Ptr")

        uid := nextTrayUid
        nextTrayUid++

        Loop 2 {
            if (ok := ShellNotifyAdd(uid, hIcon, procName))
                break
            Sleep(500)      ; a busy Explorer can add the icon after the call has given up
            if (ok := DiagProbeIconExists(scriptGuiHwnd, uid))
                break
        }
        if (ok)
            Groups[procName] := { windows: [hwnd], trayUid: uid, hIcon: hIcon }
        else
            DllCall("DestroyIcon", "Ptr", hIcon)
    }
    Critical(prevCritical)
    if (!ok)
        MsgBox("Windows did not add a tray icon for " procName ", so its window does not go to the tray.",
               "minimize-to-tray", "IconX")
    return ok
}

StashAlreadyHidden(entry) {
    ; Rescue path: window is already hidden from a previous session. We just
    ; need to re-register it in Groups + tray. The hidden.json entry was
    ; written by the previous session and stays in place.
    hwnd := entry.hwnd
    if (!DllCall("IsWindow", "Ptr", hwnd) || DllCall("IsWindowVisible", "Ptr", hwnd)) {
        HiddenState_Remove(hwnd)    ; closed, or shown by its app, while the dialog was open
        return
    }
    if (!RegisterTrayGroup(hwnd, entry.procName, entry.appPath)) {
        if (ShowHiddenWindow(hwnd))     ; no icon to restore it from, so show it
            HiddenState_Remove(hwnd)
        return
    }
    UpdateGroupTooltip(entry.procName)
}

UpdateGroupTooltip(procName) {
    global Groups
    if (!Groups.Has(procName))
        return
    group := Groups[procName]
    n := group.windows.Length
    tip := procName " (" n " window" (n == 1 ? "" : "s") ")"
    ShellNotifyModifyTooltip(group.trayUid, group.hIcon, tip)
}

DestroyGroup(procName) {
    global Groups
    if (!Groups.Has(procName))
        return
    group := Groups[procName]
    ShellNotifyDelete(group.trayUid)
    if (group.hIcon)
        DllCall("DestroyIcon", "Ptr", group.hIcon)
    Groups.Delete(procName)
}

RestoreSpecific(procName, hwnd, *) {
    if (HwndToGroup(hwnd) == procName && !RestoreWindow(procName, hwnd, &hung))
        NotifyBlocked(procName, "show", hung)
}

RestoreAll(procName, *) {
    global Groups
    if (!Groups.Has(procName))
        return
    ; Work from a copy, top of stack first: windows can close, and new ones can be hidden,
    ; while this runs.
    snapshot := Groups[procName].windows.Clone()
    blocked := false, anyHung := false
    i := snapshot.Length
    while (i >= 1) {
        if (HwndToGroup(snapshot[i]) == procName && !RestoreWindow(procName, snapshot[i], &hung)) {
            blocked := true
            anyHung := anyHung || hung
        }
        i--
    }
    if (blocked)
        NotifyBlocked(procName, "show", anyHung)
}

CloseAll(procName, *) {
    global Groups
    if (!Groups.Has(procName))
        return
    group := Groups[procName]
    ; Clone the array - WinClose may trigger the destroy hook which mutates the stack.
    snapshot := group.windows.Clone()
    for hwnd in snapshot {
        try WinClose("ahk_id " hwnd)
    }
    ; The EVENT_OBJECT_DESTROY hook handles bookkeeping as windows die.
    ; If a WinClose is blocked (cancel prompt), that window stays in the stack
    ; and the tray icon persists with the survivors.
}

;------------------------------------------------------------------------------
; Shell_NotifyIcon wrappers (NIM_ADD / NIM_MODIFY / NIM_DELETE)
;------------------------------------------------------------------------------
BuildNid(uid, flags, hIcon := 0, tooltip := "") {
    global NID_SIZE, scriptGuiHwnd, WM_TRAYCALLBACK
    nid := Buffer(NID_SIZE, 0)

    NumPut("UInt", NID_SIZE,         nid, 0)    ; cbSize
    NumPut("Ptr",  scriptGuiHwnd,    nid, 8)    ; hWnd
    NumPut("UInt", uid,              nid, 16)   ; uID
    NumPut("UInt", flags,            nid, 20)   ; uFlags
    NumPut("UInt", WM_TRAYCALLBACK,  nid, 24)   ; uCallbackMessage
    NumPut("Ptr",  hIcon,            nid, 32)   ; hIcon

    ; szTip is a WCHAR[128] at offset 40 (Unicode, 256 bytes).
    if (tooltip != "")
        StrPut(tooltip, nid.Ptr + 40, 127, "UTF-16")

    return nid
}

ShellNotifyAdd(uid, hIcon, tooltip) {
    global NIM_ADD, NIF_MESSAGE, NIF_ICON, NIF_TIP
    flags := NIF_MESSAGE | NIF_ICON | NIF_TIP
    nid := BuildNid(uid, flags, hIcon, tooltip)
    return DllCall("shell32\Shell_NotifyIconW", "UInt", NIM_ADD, "Ptr", nid.Ptr, "Int")
}

ShellNotifyModifyTooltip(uid, hIcon, tooltip) {
    global NIM_MODIFY, NIF_ICON, NIF_TIP
    flags := NIF_ICON | NIF_TIP
    nid := BuildNid(uid, flags, hIcon, tooltip)
    return DllCall("shell32\Shell_NotifyIconW", "UInt", NIM_MODIFY, "Ptr", nid.Ptr, "Int")
}

ShellNotifyDelete(uid) {
    global NIM_DELETE
    nid := BuildNid(uid, 0)
    return DllCall("shell32\Shell_NotifyIconW", "UInt", NIM_DELETE, "Ptr", nid.Ptr, "Int")
}

;------------------------------------------------------------------------------
; Helpers
;------------------------------------------------------------------------------
GetExeIcon(exePath) {
    ; Returns an HICON for the first large icon embedded in exePath, or 0 on failure.
    ; Caller is responsible for DestroyIcon.
    hIconLarge := 0
    count := DllCall("shell32\ExtractIconExW"
                     , "WStr", exePath
                     , "Int",  0           ; nIconIndex (0 = first)
                     , "Ptr*", &hIconLarge
                     , "Ptr",  0           ; phiconSmall - NULL: a pointer here would get us
                                           ; a second icon handle to destroy
                     , "UInt", 1
                     , "UInt")
    return (count >= 1 && hIconLarge) ? hIconLarge : 0
}

HwndToGroup(hwnd) {
    ; Reverse lookup: returns the processName of the group containing hwnd, or "" if not tracked.
    global Groups
    for procName, group in Groups {
        for trackedHwnd in group.windows {
            if (trackedHwnd == hwnd)
                return procName
        }
    }
    return ""
}

;==============================================================================
; Tray callback (WM_TRAYCALLBACK)
;==============================================================================
OnTrayMessage(wParam, lParam, msg, hwnd) {
    global Groups, WM_LBUTTONUP, WM_RBUTTONUP, WM_CONTEXTMENU

    uid := wParam
    event := lParam & 0xFFFF  ; low word is the mouse event

    ; Find the group with this trayUid
    foundProcName := ""
    for procName, group in Groups {
        if (group.trayUid == uid) {
            foundProcName := procName
            break
        }
    }
    if (foundProcName == "")
        return

    group := Groups[foundProcName]

    if (event == WM_LBUTTONUP) {
        ; Restore the top of the stack
        if (group.windows.Length == 0) {
            DestroyGroup(foundProcName)
            return
        }
        if (!RestoreWindow(foundProcName, group.windows[group.windows.Length], &hung))
            NotifyBlocked(foundProcName, "show", hung)
        return
    }

    if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
        ShowGroupMenu(foundProcName)
        return
    }
}

ShowGroupMenu(procName) {
    global Groups
    if (Groups.Has(procName))
        BuildGroupMenu(procName).Show()
}

BuildGroupMenu(procName) {
    global Groups
    group := Groups[procName]

    groupMenu := Menu()
    ; Per-window items, top of stack first
    i := group.windows.Length
    while (i >= 1) {
        hwnd := group.windows[i]
        title := ""
        try title := WinGetTitle("ahk_id " hwnd)
        if (title == "")
            title := "(no title)"
        ; Truncate long titles for menu sanity
        if (StrLen(title) > 80)
            title := SubStr(title, 1, 77) . "..."
        ; Insert, not Add: Add with a name the menu already has CHANGES that item, so of two
        ; windows with the same title only one would be listed. "&&" shows a literal "&".
        groupMenu.Insert(, StrReplace(title, "&", "&&"), RestoreSpecific.Bind(procName, hwnd))
        i--
    }
    groupMenu.Insert()  ; separator
    groupMenu.Insert(, "Restore &All", RestoreAll.Bind(procName))
    groupMenu.Insert(, "Close A&ll",   CloseAll.Bind(procName))
    return groupMenu
}

;==============================================================================
; TaskbarCreated - explorer (re)created the notification area
;==============================================================================
OnTaskbarCreated(wParam, lParam, msg, hwnd) {
    DiagLog("TASKBARCREATED received")
    ReassertTrayIcons("TaskbarCreated")
}

; Set the tray icon to match the current update state: the blue-dot-badged icon
; when an update is available, otherwise the normal app icon.
SetTrayIconForUpdateState() {
    global UpdateAvailable, appUpdateIconPath, BASE_ICON_TIP
    if (A_IsCompiled)
        try
            FileInstall("assets\app-update.ico", appUpdateIconPath, true)
    if (UpdateAvailable) {
        try TraySetIcon(appUpdateIconPath)   ; without the file only the dot is missing
        ; Tooltip explains the blue dot.
        try A_IconTip := "minimize-to-tray`n"
                       . "** Update available - click the icon for details **`n"
                       . "Win+Shift+Z or middle-click a title bar to minimize"
        return
    }
    try A_IconTip := BASE_ICON_TIP
    if (A_IsCompiled) {
        try TraySetIcon(A_ScriptFullPath)        ; embedded app icon
    } else {
        iconPath := A_ScriptDir "\assets\app.ico"
        if (FileExist(iconPath))
            try TraySetIcon(iconPath)
    }
}

; Re-register all tray icons after the shell dropped them (explorer restart, or the
; long-uptime AHK-icon loss the heartbeat self-heals). AHK still thinks its icon is
; registered, so TraySetIcon alone would NIM_MODIFY a nonexistent icon (silent fail);
; toggling A_IconHidden forces a full NIM_DELETE + NIM_ADD. SetTrayIconForUpdateState
; then re-applies the correct (badged-or-not) icon so the update dot survives recovery.
ReassertTrayIcons(reason) {
    global Groups
    A_IconHidden := true
    A_IconHidden := false
    SetTrayIconForUpdateState()
    for procName, group in Groups {
        ShellNotifyAdd(group.trayUid, group.hIcon, procName)
        UpdateGroupTooltip(procName)
    }
    DiagLog("REASSERT (" reason ")")
}

;==============================================================================
; TRAY-ICON-LOSS TELEMETRY + SELF-HEAL
;------------------------------------------------------------------------------
; The always-on AHK built-in tray icon (A_ScriptHwnd / uID ~0x404) can vanish
; after long uptime while the per-app manual icons (scriptGuiHwnd) survive, and
; only an explorer restart restored it - i.e. the shell drops the AHK icon on an
; event that does NOT raise TaskbarCreated (the process runs elevated). It can't
; be reproduced on demand, so this ships in the release: a 30 s heartbeat probes
; the icon (read-only NIM_MODIFY, no flicker) and, whenever the icon is absent -
; whether it vanished mid-session OR was already gone when we first looked (absent at
; startup) - logs the coinciding power/session/display event AND re-asserts the icon so
; it self-heals. (The uID is fixed at 0x404, not discovered, so an icon missing at
; startup is reported as ABSENT, never as an un-actionable "unknown".) Surface the log
; once it fires to confirm the trigger. The permanent fix (DiagScheduleRecover +
; ChangeWindowMessageFilterEx) re-registers the icon proactively on those same events
; so it never stays gone; this telemetry remains to confirm it and catch residuals.
; Log: %LOCALAPPDATA%\bilbospocketses\minimize-to-tray\tray-diag.log
;==============================================================================
DiagInit() {
    global APP_DATA_DIR, DIAG_LOG_FILE, scriptGuiHwnd, APP_VERSION, MsgFilterAllowed
    DIAG_LOG_FILE := APP_DATA_DIR "\tray-diag.log"

    DiagLog("==== DiagInit ==== version=" APP_VERSION
        . " compiled=" (A_IsCompiled ? 1 : 0)
        . " admin=" (A_IsAdmin ? 1 : 0)
        . " ahk=" A_AhkVersion
        . " scriptHwnd=" Format("0x{:X}", A_ScriptHwnd)
        . " stubGuiHwnd=" Format("0x{:X}", scriptGuiHwnd))
    DiagLog("MSGFILTER TaskbarCreated allowed: " (MsgFilterAllowed != "" ? MsgFilterAllowed : "n/a"))

    ; Power (WM_POWERBROADCAST 0x0218) + display (WM_DISPLAYCHANGE 0x007E) are
    ; system broadcasts to top-level windows. Session (WM_WTSSESSION_CHANGE 0x02B1)
    ; needs explicit registration to deliver lock/unlock/RDP. All three also drive the
    ; proactive re-registration (DiagScheduleRecover) in their handlers below.
    OnMessage(0x0218, DiagOnPower)
    OnMessage(0x007E, DiagOnDisplay)
    OnMessage(0x02B1, DiagOnSession)
    try DllCall("Wtsapi32\WTSRegisterSessionNotification", "Ptr", A_ScriptHwnd, "UInt", 0)  ; NOTIFY_FOR_THIS_SESSION

    ; Confirm the tray icon's uID and start the heartbeat. The -3s delay lets the tray
    ; icon settle at startup (mirrors the ShowAbout -800 pattern).
    SetTimer(DiagDiscoverAndStart, -3000)
}

DiagLog(msg) {
    ; The heartbeat adds a line every 30 s, so keep the log to one 1 MB file plus the one
    ; before it.
    global DIAG_LOG_FILE
    try {
        if (FileExist(DIAG_LOG_FILE) && FileGetSize(DIAG_LOG_FILE) > 1048576)
            FileMove(DIAG_LOG_FILE, RegExReplace(DIAG_LOG_FILE, "i)\.log$", ".prev.log"), true)
    }
    ; Local time, by the digits: FormatTime would write it in the calendar chosen in Windows (see IsoUtc).
    stamp := RegExReplace(A_Now, "^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)$", "$1-$2-$3 $4:$5:$6")
    try FileAppend(stamp "  " WithoutAccountName(msg) "`n", DIAG_LOG_FILE, "UTF-8")
}

WithoutAccountName(msg) {
    ; People send the log with a report, so it does not say the name of their account: the profile folder is written as
    ; %USERPROFILE%. A folder whose name only begins the same stays (Alan, Al.PC or "Al Smith" beside Al).
    if ((profile := EnvGet("USERPROFILE")) != "")
        msg := RegExReplace(msg, "i)" RegExReplace(profile, "[\\.+*?|^$(){}\[\]]", "\$0") "(?![.'_-]?[\pL\pN]| [^\\/:*?`"<>|]*\\)", "%USERPROFILE%")
    return msg
}

DiagProbeIconExists(hWnd, uid) {
    ; Read-only existence probe: NIM_MODIFY with uFlags=0 returns nonzero iff the
    ; (hWnd,uid) notify icon is currently registered with the shell. No visible change.
    global NID_SIZE, NIM_MODIFY
    nid := Buffer(NID_SIZE, 0)
    NumPut("UInt", NID_SIZE, nid, 0)    ; cbSize
    NumPut("Ptr",  hWnd,     nid, 8)    ; hWnd
    NumPut("UInt", uid,      nid, 16)   ; uID
    NumPut("UInt", 0,        nid, 20)   ; uFlags = 0 (probe only)
    return DllCall("shell32\Shell_NotifyIconW", "UInt", NIM_MODIFY, "Ptr", nid.Ptr, "Int")
}

DiagDiscoverAndStart() {
    global DiagAhkUid, DiagLastAhkPresent
    ; The built-in icon's uID is fixed at 0x404 (proven for AHK v2.0.26).
    ; We do NOT "discover or give up": if 0x404 is absent at startup but some other uID
    ; on A_ScriptHwnd is present, a future AHK moved it -> adopt + warn. But a genuinely
    ; absent icon (no uID present at all - the exact bug we hunt) must NOT disable
    ; detection: we keep 0x404 and let the heartbeat report ABSENT and self-heal. This
    ; is the fix for the old one-shot discovery that logged NOT-FOUND -> "unknown"
    ; forever and could never see an icon already missing when it first looked.
    if (!DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid)) {
        for i, uid in [0x405, 0x403, 0x406, 0x407, 0x402, 0x401, 1] {
            if (DiagProbeIconExists(A_ScriptHwnd, uid)) {
                DiagLog("DISCOVER WARNING: 0x404 absent, adopting present uID " Format("0x{:X}", uid) " (AHK runtime changed the tray uID?)")
                DiagAhkUid := uid
                break
            }
        }
    }
    startup := DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid) ? "present" : "ABSENT"
    DiagLog("DISCOVER ahkUid=" Format("0x{:X}", DiagAhkUid) " startupState=" startup)
    DiagLastAhkPresent := -1   ; force the first heartbeat to treat absence as an episode start
    DiagHeartbeat()
    SetTimer(DiagHeartbeat, 30000)   ; every 30s
    ; Startup-race coverage: the icon can be dropped during the first seconds (display
    ; settle at logon/unlock) with no TaskbarCreated to re-add it. Probe-and-recover a
    ; couple of times early, on top of the 30s heartbeat. Probe-gated, so no-op if fine.
    SetTimer(() => DiagRecoverIfAbsent("startup-settle-5s"), -5000)
    SetTimer(() => DiagRecoverIfAbsent("startup-settle-12s"), -12000)
}

DiagHeartbeat() {
    global Groups, scriptGuiHwnd, DiagAhkUid, DiagLastAhkPresent, DiagHbCount
    Critical    ; don't let the proactive-recover timer interrupt a reassert mid-flight
    DiagHbCount += 1
    ; uID is fixed, so this is a definite present(1)/absent(0) - never "unknown". That is
    ; what lets us catch an icon already gone at startup (DiagLastAhkPresent = -1).
    ahk := DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid) ? 1 : 0
    total := 0
    present := 0
    for procName, group in Groups {
        total += 1
        if (DiagProbeIconExists(scriptGuiHwnd, group.trayUid)) {
            present += 1
        } else {
            ; The app icon can be fine while this one is gone, and it is the only way back to
            ; its windows.
            added := ShellNotifyAdd(group.trayUid, group.hIcon, procName)
            UpdateGroupTooltip(procName)
            DiagLog("per-app icon missing, re-added (" (added ? "ok" : "failed") "): " procName)
        }
    }
    DiagLog("HB ahkIcon=" (ahk ? "present" : "ABSENT") " perApp=" present "/" total)

    if (ahk = 0 && DiagLastAhkPresent != 0) {
        ; Entered an absence episode - either a mid-session loss (was present) or the
        ; icon was already absent on our first probe (absent at startup). Both are real
        ; and both are alerted. The POWER/SESSION/DISPLAY lines just above name the
        ; coinciding trigger. Re-assert to self-heal, then re-probe to record the result.
        if (DiagLastAhkPresent = 1)
            DiagLog("*** TRANSITION: AHK built-in tray icon LOST (present -> absent) ***")
        else
            DiagLog("*** ABSENT AT STARTUP: AHK built-in tray icon not registered ***")
        ReassertTrayIcons("heartbeat-recover")
        ahk := DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid) ? 1 : 0
        DiagLog("  recover result: ahkIcon=" (ahk = 1 ? "present" : "STILL-ABSENT"))
    } else if (ahk = 0 && DiagLastAhkPresent = 0) {
        ; Persistent absence: the episode was already logged + alerted. Retry the
        ; self-heal quietly every 10th tick (~5 min); the "absent" token here is one the
        ; email scanner does NOT match, so an ongoing outage nags once, not every 30s.
        if (Mod(DiagHbCount, 10) = 0) {
            ReassertTrayIcons("heartbeat-retry")
            ahk := DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid) ? 1 : 0
            if (ahk = 1)
                DiagLog("--- AHK built-in tray icon RECOVERED (retry) ---")
            else
                DiagLog("  retry result: ahkIcon=absent")
        }
    } else if (ahk = 1 && DiagLastAhkPresent = 0) {
        DiagLog("--- AHK built-in tray icon RECOVERED (absent -> present) ---")
    }
    DiagLastAhkPresent := ahk
}

; --- Proactive icon recovery (event-driven) --------------------------------------
; The shell can drop the built-in tray icon on a notification-area rebuild (display
; change, session unlock/RDP, resume) WITHOUT raising TaskbarCreated, so nothing re-adds
; it and the heartbeat only catches it up to 30s later. The display/power/session
; handlers react to the very events that coincide with the loss and re-register
; immediately. Probe-gated so there is no NIM_DELETE/ADD flicker when the icon is fine,
; and debounced so a burst of events (a multi-monitor resolution dance) collapses to one.
DiagScheduleRecover(reason) {
    global DiagPendingRecoverReason
    DiagPendingRecoverReason := reason
    SetTimer(DiagRecoverProbe, -1500)   ; single-shot; repeated calls reset the countdown
}

DiagRecoverProbe() {
    global DiagPendingRecoverReason
    DiagRecoverIfAbsent(DiagPendingRecoverReason)
}

DiagRecoverIfAbsent(reason) {
    global DiagAhkUid
    Critical    ; atomic w.r.t. the heartbeat's own reassert
    if (DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid))
        return                       ; icon is fine - nothing to do, no flicker
    DiagLog("PROACTIVE-RECOVER (" reason "): icon absent, re-asserting")
    ReassertTrayIcons(reason)
    ok := DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid) ? 1 : 0
    ; Deliberately does NOT touch DiagLastAhkPresent: if this recovers the icon before the
    ; heartbeat notices, no false alert fires; if it fails, the heartbeat still sees the
    ; absence as a fresh episode and emails. "absent" here is a token the scanner ignores.
    DiagLog("  proactive result: ahkIcon=" (ok ? "present" : "absent"))
}

DiagOnPower(wParam, lParam, msg, hwnd) {
    static names := Map(0x4,"APMSUSPEND", 0x7,"APMRESUMESUSPEND", 0xA,"APMRESUMECRITICAL", 0x12,"APMRESUMEAUTOMATIC", 0x9,"APMPOWERSTATUSCHANGE")
    ev := names.Has(wParam) ? names[wParam] : Format("0x{:X}", wParam)
    DiagLog("POWER " ev)
    DiagScheduleRecover("power-" ev)
}

DiagOnDisplay(wParam, lParam, msg, hwnd) {
    DiagLog("DISPLAYCHANGE bpp=" wParam " " (lParam & 0xFFFF) "x" ((lParam >> 16) & 0xFFFF))
    DiagScheduleRecover("displaychange")
}

DiagOnSession(wParam, lParam, msg, hwnd) {
    static names := Map(0x1,"CONSOLE_CONNECT", 0x2,"CONSOLE_DISCONNECT", 0x3,"REMOTE_CONNECT", 0x4,"REMOTE_DISCONNECT", 0x5,"SESSION_LOGON", 0x6,"SESSION_LOGOFF", 0x7,"SESSION_LOCK", 0x8,"SESSION_UNLOCK", 0x9,"SESSION_REMOTE_CONTROL")
    ev := names.Has(wParam) ? names[wParam] : Format("0x{:X}", wParam)
    DiagLog("SESSION " ev)
    DiagScheduleRecover("session-" ev)
}

;==============================================================================
; Orphan cleanup - event-driven via SetWinEventHook(EVENT_OBJECT_DESTROY)
;==============================================================================
OnWinEvent(hHook, event, hwnd, idObject, idChild, idEventThread, dwmsEventTime) {
    global OBJID_WINDOW, CHILDID_SELF

    ; Filter: only top-level window destroys, not their child object destroys. The ids are
    ; 32-bit values in 64-bit callback slots, whose upper halves are undefined.
    if ((idObject & 0xFFFFFFFF) != OBJID_WINDOW || (idChild & 0xFFFFFFFF) != CHILDID_SELF)
        return
    if (HwndToGroup(hwnd) != "")
        UntrackWindow(hwnd)
}

;==============================================================================
; OnExit cleanup - restore every hidden window before quitting
;==============================================================================
Cleanup(reason, code) {
    global Groups, hWinEventHook, cleanupRestoreOnExit

    ; Unhook the WinEvent listener first so destroy events during cleanup do not double-fire.
    if (hWinEventHook) {
        DllCall("UnhookWinEvent", "Ptr", hWinEventHook)
        hWinEventHook := 0
    }

    ; Tray icons + in-memory state are always cleaned. The only conditional bit is
    ; whether we restore the hidden windows (and clear the rescue state file) - that
    ; depends on the user's choice via ConfirmExitFromMenu (or the safe default true
    ; for non-user-initiated exits like logoff, shutdown, Velopack update).
    ; Critical: another thread must not hide or untrack a window halfway through.
    Critical("On")
    SetWinDelay(-1)     ; no 100 ms pause per window: a copy replacing us is waiting
    if (cleanupRestoreOnExit || !HiddenState_Save(HiddenState_Records())) {
        ; (Leave Hidden is only honored when the record of what is hidden is on disk.)
        ; Everything still hidden: the tray's windows, and those of an unanswered rescue
        ; dialog. A window that cannot be shown keeps its record for the next launch.
        hidden := []
        for procName, group in Groups
            hidden.Push(group.windows*)
        for entry in RescueDialogEntries()
            hidden.Push(entry.hwnd)
        shown := Map()
        for hwnd in hidden {
            if (ShowHiddenWindow(hwnd))
                shown[hwnd] := true
        }
        left := []
        for entry in HiddenState_Records() {
            if (!shown.Has(entry.hwnd))
                left.Push(entry)
        }
        HiddenState_Save(left)      ; once for all of them: each write can take a while
    }
    for procName, group in Groups {
        ShellNotifyDelete(group.trayUid)
        if (group.hIcon)
            DllCall("DestroyIcon", "Ptr", group.hIcon)
    }
    Groups.Clear()
    ; Not restoring leaves hidden.json populated, so the next launch surfaces them via rescue.
}

;==============================================================================
; v1.0.7 rescue mode - persistent hidden-window state + log helper
;==============================================================================

FormatHiddenAtLocalShort(isoUtcString) {
    ; Convert "YYYY-MM-DDTHH:mm:ssZ" (UTC) to local-time "HH:mm".
    ; Storage stays UTC for portability across timezones; display converts on render.
    ; UTC->local offset comes from the difference between local now and UTC now.
    if (StrLen(isoUtcString) < 19)
        return ""
    ; Strip ISO punctuation to AHK's "YYYYMMDDHH24MISS" stamp format.
    stampUtc := SubStr(isoUtcString,  1, 4)
              . SubStr(isoUtcString,  6, 2)
              . SubStr(isoUtcString,  9, 2)
              . SubStr(isoUtcString, 12, 2)
              . SubStr(isoUtcString, 15, 2)
              . SubStr(isoUtcString, 18, 2)
    offsetSeconds := DateDiff(A_Now, A_NowUTC, "Seconds")
    try
        return FormatTime(DateAdd(stampUtc, offsetSeconds, "Seconds"), "HH:mm")
    return ""       ; not a date: versions before 1.0.34 wrote the year of the user's own calendar
}

IsoUtc(stamp) {
    ; "YYYYMMDDHH24MISS" to "YYYY-MM-DDTHH:mm:ssZ". FormatTime would write the date in the
    ; calendar chosen in Windows, for example with the year 1405.
    return RegExReplace(stamp, "^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)$", "$1-$2-$3T$4:$5:$6Z")
}

LogRescue(message) {
    ; Append a timestamped line to rescue.log. Best-effort - never throws.
    ; Strip embedded newlines from message so multi-line content (window titles,
    ; exception messages) doesn't split a single record into multiple log lines.
    global RESCUE_LOG_FILE
    if (RESCUE_LOG_FILE == "")
        return
    try {
        clean := StrReplace(StrReplace(WithoutAccountName(message), "`r", ""), "`n", " ")
        line  := IsoUtc(A_NowUTC) " " clean "`n"
        FileAppend(line, RESCUE_LOG_FILE, "UTF-8")
    }
}

JsonEscapeString(s) {
    ; Escape the named JSON control characters (\\, \", \r, \n, \t, \b, \f).
    ; Raw codepoints 0x00-0x08 / 0x0B / 0x0E-0x1F are passed through unchanged.
    ; This is acceptable because our schema is internal (only this app writes
    ; and reads these files) and window titles / paths effectively never
    ; contain those raw codepoints. The file remains valid UTF-8 throughout.
    s := StrReplace(s, "\", "\\")
    s := StrReplace(s, '"', '\"')
    s := StrReplace(s, "`r", "\r")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", "\t")
    s := StrReplace(s, Chr(8),  "\b")
    s := StrReplace(s, Chr(12), "\f")
    return s
}

JsonEncodeHiddenState(windows) {
    ; Minified output. windows is an Array of objects with hwnd/pid/procName/procPath/title/hiddenAt.
    parts := []
    for entry in windows {
        obj :=  '{"hwnd":'        entry.hwnd
            .   ',"pid":'         entry.pid
            .   ',"procName":"'   JsonEscapeString(entry.procName) '"'
            .   ',"procPath":"'   JsonEscapeString(entry.procPath) '"'
            .   ',"appPath":"'    JsonEscapeString(entry.appPath)  '"'
            .   ',"title":"'      JsonEscapeString(entry.title)    '"'
            .   ',"hiddenAt":"'   JsonEscapeString(entry.hiddenAt) '"}'
        parts.Push(obj)
    }
    body := ""
    for i, p in parts {
        body .= (i > 1 ? "," : "") p
    }
    return '{"version":1,"windows":[' body "]}"
}

JsonUnescapeString(s) {
    s := StrReplace(s, "\\", Chr(1))         ; placeholder so we don't double-decode
    s := StrReplace(s, '\"', '"')
    s := StrReplace(s, "\r", "`r")
    s := StrReplace(s, "\n", "`n")
    s := StrReplace(s, "\t", "`t")
    s := StrReplace(s, "\b", Chr(8))
    s := StrReplace(s, "\f", Chr(12))
    s := StrReplace(s, "\/", "/")
    s := StrReplace(s, Chr(1), "\")           ; restore literal backslash
    return s
}

FindJsonBalanced(text, startPos, openChar, closeChar) {
    ; Walk `text` starting at the openChar at `startPos`, respecting string
    ; literals ("..." with backslash escapes), until the matching closeChar.
    ; Used to locate array / object boundaries without being fooled by
    ; literal `]` or `}` inside string fields (e.g., window titles like
    ; "[3] Notifications - Chrome" or "[Working] file.ts").
    ; Returns the 1-based position of the matching closeChar, or 0 if not found.
    if (SubStr(text, startPos, 1) != openChar)
        return 0
    depth     := 1
    inString  := false
    escape    := false
    i         := startPos + 1
    len       := StrLen(text)
    while (i <= len) {
        ch := SubStr(text, i, 1)
        if (escape) {
            escape := false
        } else if (ch == "\") {
            escape := true
        } else if (ch == '"') {
            inString := !inString
        } else if (!inString) {
            if (ch == openChar) {
                depth++
            } else if (ch == closeChar) {
                depth--
                if (depth == 0)
                    return i
            }
        }
        i++
    }
    return 0
}

JsonDecodeHiddenState(text) {
    ; Returns Array of entries with .hwnd/.pid (Integer) and .procName/.procPath/.title/.hiddenAt (String).
    ; Returns [] on any parse failure - we re-write fresh on next operation.
    out := []
    if (text == "")
        return out
    ; Find the "windows" array
    pos := InStr(text, '"windows"')
    if (!pos)
        return out
    pos := InStr(text, "[", , pos)
    if (!pos)
        return out
    end := FindJsonBalanced(text, pos, "[", "]")
    if (!end)
        return out
    body := SubStr(text, pos + 1, end - pos - 1)

    ; Iterate object literals { ... }
    p := 1
    while (p <= StrLen(body)) {
        objStart := InStr(body, "{", , p)
        if (!objStart)
            break
        objEnd := FindJsonBalanced(body, objStart, "{", "}")
        if (!objEnd)
            break
        obj := SubStr(body, objStart, objEnd - objStart + 1)
        entry := ParseHiddenEntry(obj)
        if (IsObject(entry))
            out.Push(entry)
        p := objEnd + 1
    }
    return out
}

ParseHiddenEntry(obj) {
    ; obj is the text of a single { ... } literal. Extract known fields.
    entry := { hwnd: 0, pid: 0, procName: "", procPath: "", appPath: "", title: "", hiddenAt: "" }
    ; Integer fields
    if RegExMatch(obj, '"hwnd"\s*:\s*(\d+)', &m)
        entry.hwnd := Integer(m[1])
    if RegExMatch(obj, '"pid"\s*:\s*(\d+)', &m)
        entry.pid := Integer(m[1])
    ; String fields (match up to closing quote, respecting backslash escapes). "*+" never goes
    ; back, so a very long title does not reach the limits of the regular expression.
    if RegExMatch(obj, '"procName"\s*:\s*"((?:\\.|[^"\\])*+)"', &m)
        entry.procName := JsonUnescapeString(m[1])
    if RegExMatch(obj, '"procPath"\s*:\s*"((?:\\.|[^"\\])*+)"', &m)
        entry.procPath := JsonUnescapeString(m[1])
    if RegExMatch(obj, '"appPath"\s*:\s*"((?:\\.|[^"\\])*+)"', &m)
        entry.appPath := JsonUnescapeString(m[1])
    if (entry.appPath == "")
        entry.appPath := entry.procPath     ; written by a version before 1.0.34
    if RegExMatch(obj, '"title"\s*:\s*"((?:\\.|[^"\\])*+)"', &m)
        entry.title := JsonUnescapeString(m[1])
    if RegExMatch(obj, '"hiddenAt"\s*:\s*"((?:\\.|[^"\\])*+)"', &m)
        entry.hiddenAt := JsonUnescapeString(m[1])
    if (entry.hwnd == 0)
        return ""    ; required field missing - drop entry
    return entry
}

HiddenState_AtomicWrite(jsonText) {
    ; Write to .tmp then MoveFileExW(MOVEFILE_REPLACE_EXISTING=1). Crash mid-write
    ; leaves either the old or new file intact, never a partial. Returns true once the
    ; file is in place. A virus scanner can hold a new file for a moment, so try again.
    global APP_DATA_DIR, HIDDEN_STATE_FILE, HIDDEN_STATE_TMP
    if (HIDDEN_STATE_FILE == "")
        return false
    Loop 5 {
        if (A_Index > 1)
            Sleep(50)
        try {
            DirCreate(APP_DATA_DIR)     ; uninstalling another copy of the app removes it
            ; Truncate-overwrite the tmp file
            if FileExist(HIDDEN_STATE_TMP)
                FileDelete(HIDDEN_STATE_TMP)
            FileAppend(jsonText, HIDDEN_STATE_TMP, "UTF-8")
            if DllCall("MoveFileExW"
                , "WStr", HIDDEN_STATE_TMP
                , "WStr", HIDDEN_STATE_FILE
                , "UInt", 1                  ; MOVEFILE_REPLACE_EXISTING
                , "Int")
                return true
            problem := "MoveFileExW failed: " A_LastError
        } catch as e {
            problem := "AtomicWrite threw: " e.Message
        }
    }
    LogRescue(problem " (dst=" HIDDEN_STATE_FILE ")")
    return false
}

HiddenState_Read(&complete := true) {
    ; complete is false when there is a file but it could not be read. A virus scanner can hold
    ; it for a moment, so try again.
    global HIDDEN_STATE_FILE
    complete := true
    if (HIDDEN_STATE_FILE == "" || !FileExist(HIDDEN_STATE_FILE))
        return []
    Loop 5 {
        if (A_Index > 1)
            Sleep(50)
        try
            return JsonDecodeHiddenState(FileRead(HIDDEN_STATE_FILE, "UTF-8"))
        catch as e
            problem := e.Message
    }
    LogRescue("HiddenState_Read failed: " problem)
    complete := false
    return []
}

HiddenState_Save(entries) {
    ; hiddenRecords holds this copy's records; when a write fails, the next save writes them.
    ; Another running copy, started from another folder, uses the same file. So every save reads
    ; it again and keeps each record this copy did not have just before the change. (Not: never
    ; had. Windows gives the handle of a closed window to a new one.) A file that cannot be read
    ; is never overwritten. Returns true once the records are on disk.
    global hiddenRecords
    before := hiddenRecords
    hiddenRecords := entries
    if (!HiddenState_Load())
        return false
    onDisk := HiddenState_Read(&complete)
    if (!complete)
        return false
    ours := Map()
    for list in [before, hiddenRecords] {
        for entry in list
            ours[entry.hwnd] := true
    }
    merged := []
    for entry in onDisk {
        if (!ours.Has(entry.hwnd))
            merged.Push(entry)
    }
    merged.Push(hiddenRecords*)
    return HiddenState_AtomicWrite(JsonEncodeHiddenState(merged))
}

HiddenState_Load() {
    ; Bring the file's records into hiddenRecords, once. Records made before the file could be
    ; read are kept. Returns false while it cannot be read.
    global hiddenRecords, hiddenRecordsLoaded
    if (hiddenRecordsLoaded)
        return true
    onDisk := HiddenState_Read(&complete)
    if (!complete)
        return false
    known := Map()
    for entry in hiddenRecords
        known[entry.hwnd] := true
    merged := []
    for entry in onDisk {
        if (!known.Has(entry.hwnd))
            merged.Push(entry)
    }
    merged.Push(hiddenRecords*)
    hiddenRecords := merged
    hiddenRecordsLoaded := true
    return true
}

HiddenState_Records() {
    global hiddenRecords
    HiddenState_Load()
    return hiddenRecords
}

HiddenState_Append(entry) {
    ; entry: hwnd, pid, procName, procPath, appPath, title.
    ; Critical here and in _Remove: read-change-write must not be interrupted by another one.
    prevCritical := Critical("On")
    survivors := []
    for old in HiddenState_Records() {
        if (old.hwnd != entry.hwnd)
            survivors.Push(old)
    }
    entry.hiddenAt := IsoUtc(A_NowUTC)
    survivors.Push(entry)
    HiddenState_Save(survivors)
    Critical(prevCritical)
}

HiddenState_Remove(hwnd) {
    prevCritical := Critical("On")
    entries := HiddenState_Records()
    survivors := []
    for entry in entries {
        if (entry.hwnd != hwnd)
            survivors.Push(entry)
    }
    if (survivors.Length != entries.Length)
        HiddenState_Save(survivors)
    Critical(prevCritical)
}

LiveHiddenEntries() {
    ; The recorded windows that still exist, still belong to the same process and are still
    ; hidden.
    survivors := []
    for entry in HiddenState_Records() {
        ; Window still exists?
        if (!DllCall("IsWindow", "Ptr", entry.hwnd, "Int"))
            continue
        ; Same process?
        try {
            currentPid := WinGetPID("ahk_id " entry.hwnd)
        } catch {
            continue
        }
        if (currentPid != entry.pid)
            continue
        ; A path we may not read (an elevated process) is no reason to give the window up.
        currentPath := entry.procPath
        try currentPath := ProcessGetPath(currentPid)
        if (currentPath != entry.procPath)
            continue
        ; Still hidden? (User may have restored it externally.)
        if (DllCall("IsWindowVisible", "Ptr", entry.hwnd, "Int"))
            continue
        survivors.Push(entry)
    }
    return survivors
}

RescueDialogEntries() => IsObject(rescueGui) ? rescueGui.entries : []

RescueOrphanedWindows() {
    ; Read tracked entries, validate each against current Windows state, prune stale.
    ; If any survivors remain, present the modal rescue dialog. Called once during
    ; Initialize() before tray-icon registration.
    if (HiddenState_Records().Length == 0)
        return

    survivors := LiveHiddenEntries()

    ; Always rewrite the file so stale entries are pruned even if we show no dialog.
    HiddenState_Save(survivors)

    if (survivors.Length == 0)
        return

    ; Show modal (Task 10 wires this).
    ShowRescueDialog(survivors)
}

ShowRescueDialog(survivors) {
    ; Build a theme-aware modal listing each orphaned window. User picks via
    ; checkboxes; buttons commit or cancel. Survivors array is the validated
    ; output of RescueOrphanedWindows.
    global rescueGui, themeState

    ; Others may ask for these while the dialog is built, so rescueGui gets it with them.
    dialog := Gui("+Resize +MinSize640x280", "Restore hidden windows")
        , dialog.entries := survivors, dialog.txtIntro := 0, dialog.lv := 0, rescueGui := dialog
    rescueGui.OnEvent("Close", OnRescueCancel)
    rescueGui.OnEvent("Escape", OnRescueCancel)
    rescueGui.MarginX := 14
    rescueGui.MarginY := 14
    rescueGui.SetFont("s10", "Segoe UI")

    intro := "Found " survivors.Length " window"
           . (survivors.Length == 1 ? "" : "s")
           . " hidden by a previous session of minimize-to-tray.`n"
           . "Restore the checked rows to view; unchecked rows return to the tray."
    txtIntro := rescueGui.AddText("xm w612", intro)
    rescueGui.txtIntro := txtIntro

    ; Suppress the native LV header (-Hdr) and use 3 Text controls above the LV as
    ; column labels. This sidesteps the WM_PAINT-subclass rabbit hole entirely:
    ; native SysHeader32 doesn't dark-theme via DarkMode_Explorer, and subclassing it
    ; to override paint triggered re-entrancy bugs on column resize. Static column
    ; widths are what we use anyway (ModifyCol below).
    ; Label x-positions are offset 6px from each column's left edge to align with the
    ; LV's internal column text padding.
    sepHorizTop := rescueGui.AddText("xm y+8 w612 h1", "")

    rescueGui.SetFont("s10 Bold", "Segoe UI")
    txtColProcess := rescueGui.AddText("xm+6 y+2 w124",  "Process")
    txtColTitle   := rescueGui.AddText("x+6 yp w374",    "Window title")
    txtColTime    := rescueGui.AddText("x+6 yp w74",     "Hidden at")
    rescueGui.SetFont("s10 Norm", "Segoe UI")
    rescueGui.colHeaders := [txtColProcess, txtColTitle, txtColTime]

    sepHorizBottom := rescueGui.AddText("xm y+2 w612 h1", "")

    LV := rescueGui.AddListView("xm y+0 w612 r10 -Hdr +Checked +Grid",
        ["Process", "Window title", "Hidden at"])
    LV.ModifyCol(1, 130)
    LV.ModifyCol(2, 380)
    LV.ModifyCol(3, 80)

    ; Vertical column separators - 5 total to frame the header row + match LV grid:
    ;   * outer-left, outer-right (match LV's outer border)
    ;   * 3 column-end dividers (Process|Title, Title|Hidden, Hidden|phantom right gutter)
    ;
    ; AHK Gui DIP positioning rounds (lvX_dip + col_dip) * dpiScale to a device pixel.
    ; The LV instead computes col_end_device = lvX_device + col_device (where col_device
    ; is the raw LVM_GETCOLUMNWIDTH value). The two rounding paths can disagree by 1
    ; device pixel, putting our DIP-positioned verticals slightly off the LV grid lines.
    ;
    ; Fix: add the verticals at placeholder positions, then SetWindowPos them in raw
    ; device pixels using the same lvX_device + col_device math the LV uses internally.
    ; Pixel-perfect alignment regardless of DPI rounding direction.
    LV.GetPos(&lvX, &lvY, &lvW, &lvH)
    col1Wdev := DllCall("SendMessageW", "Ptr", LV.Hwnd, "UInt", 0x101D, "Ptr", 0, "Ptr", 0, "Int")
    col2Wdev := DllCall("SendMessageW", "Ptr", LV.Hwnd, "UInt", 0x101D, "Ptr", 1, "Ptr", 0, "Int")
    col3Wdev := DllCall("SendMessageW", "Ptr", LV.Hwnd, "UInt", 0x101D, "Ptr", 2, "Ptr", 0, "Int")
    dpiScale := A_ScreenDPI / 96

    sepHorizTop.GetPos(&topX, &topY, &topW, &topH)
    sepHorizBottom.GetPos(&botX, &botY, &botW, &botH)
    vertY := topY
    vertH := (botY + botH) - topY

    ; Placeholder positions - replaced by SetWindowPos below.
    vertOuterL := rescueGui.AddText("xm yp w1 h1", "")
    vertCol1   := rescueGui.AddText("xm yp w1 h1", "")
    vertCol2   := rescueGui.AddText("xm yp w1 h1", "")
    vertCol3   := rescueGui.AddText("xm yp w1 h1", "")
    vertOuterR := rescueGui.AddText("xm yp w1 h1", "")

    ; Device-pixel coordinates for SetWindowPos.
    lvXdev   := Round(lvX * dpiScale)
    lvWdev   := Round(lvW * dpiScale)
    vertYdev := Round(vertY * dpiScale)
    vertHdev := Round((vertY + vertH) * dpiScale) - vertYdev
    SWP      := 0x0014   ; SWP_NOZORDER | SWP_NOACTIVATE

    ; LV has WS_BORDER (1px outer border). Outer verticals sit ON the border at lvXdev
    ; and lvXdev+lvWdev-1. Inner verticals must use the LV's CLIENT origin which is
    ; 1px inside the outer left border - hence the +1 below.
    lvInnerX := lvXdev + 1

    DllCall("SetWindowPos", "Ptr", vertOuterL.Hwnd, "Ptr", 0,
        "Int", lvXdev,                                          "Int", vertYdev,
        "Int", 1, "Int", vertHdev, "UInt", SWP)
    DllCall("SetWindowPos", "Ptr", vertCol1.Hwnd,   "Ptr", 0,
        "Int", lvInnerX + col1Wdev,                              "Int", vertYdev,
        "Int", 1, "Int", vertHdev, "UInt", SWP)
    DllCall("SetWindowPos", "Ptr", vertCol2.Hwnd,   "Ptr", 0,
        "Int", lvInnerX + col1Wdev + col2Wdev,                   "Int", vertYdev,
        "Int", 1, "Int", vertHdev, "UInt", SWP)
    DllCall("SetWindowPos", "Ptr", vertCol3.Hwnd,   "Ptr", 0,
        "Int", lvInnerX + col1Wdev + col2Wdev + col3Wdev,        "Int", vertYdev,
        "Int", 1, "Int", vertHdev, "UInt", SWP)
    DllCall("SetWindowPos", "Ptr", vertOuterR.Hwnd, "Ptr", 0,
        "Int", lvXdev + lvWdev - 1,                              "Int", vertYdev,
        "Int", 1, "Int", vertHdev, "UInt", SWP)

    rescueGui.colSeparators := [sepHorizTop, sepHorizBottom,
                                 vertOuterL, vertCol1, vertCol2, vertCol3, vertOuterR]

    ; Stash survivor entries on the LV via a parallel array (LV row index -> entry).
    rescueGui.entries := survivors
    for entry in survivors {
        timeShort := FormatHiddenAtLocalShort(entry.hiddenAt)
        LV.Add("Check", entry.procName, entry.title, timeShort)
    }
    rescueGui.lv := LV

    btnRestoreSelected := rescueGui.AddButton("xm w180 h32", "&Restore Selected")
    btnRestoreSelected.OnEvent("Click", OnRescueRestoreSelected)
    btnRestoreAll := rescueGui.AddButton("x+10 yp w160 h32 Default", "Restore &All")
    btnRestoreAll.OnEvent("Click", OnRescueRestoreAll)
    btnCancel := rescueGui.AddButton("x+10 yp w160 h32", "Send All to &Tray")
    btnCancel.OnEvent("Click", OnRescueCancel)

    rescueGui.btnRestoreSelected := btnRestoreSelected
    rescueGui.btnRestoreAll      := btnRestoreAll
    rescueGui.btnCancel          := btnCancel

    ApplyThemeToRescue()

    rescueGui.Show("AutoSize Center")
}

ApplyThemeToRescue() {
    global rescueGui, themeState
    if (!IsObject(rescueGui))
        return
    pal := GetThemePalette(themeState)
    try rescueGui.BackColor := pal.bg

    ; Intro Text color follows pal.text - parent BackColor alone isn't enough because the
    ; Text control retains its initially-set text color (which was the light-theme default).
    if (IsObject(rescueGui.txtIntro)) {
        try rescueGui.txtIntro.Opt("c" pal.text)
        try rescueGui.txtIntro.Redraw()
    }

    ; Column header labels (Text controls above the LV - native header suppressed via -Hdr).
    if (rescueGui.HasProp("colHeaders") && IsObject(rescueGui.colHeaders)) {
        for ctrl in rescueGui.colHeaders {
            try ctrl.Opt("c" pal.headerFg)
            try ctrl.Redraw()
        }
    }

    ; Grid separators (vertical column dividers + horizontal under-header line).
    ; Uses pal.gridLine (separate from buttonBorder) tuned to match the LV body's
    ; auto-drawn grid color in each theme.
    if (rescueGui.HasProp("colSeparators") && IsObject(rescueGui.colSeparators)) {
        for sep in rescueGui.colSeparators {
            try sep.Opt("Background" pal.gridLine)
            try sep.Redraw()
        }
    }

    ; ListView body color via AHK Gui options.
    if (IsObject(rescueGui.lv)) {
        try rescueGui.lv.Opt("Background" pal.bg " c" pal.title)
        try rescueGui.lv.Redraw()
    }

    ; DWM dark title bar (Win10 19041+ / all Win11)
    val := (themeState = "dark") ? 1 : 0
    try DllCall("dwmapi\DwmSetWindowAttribute"
        , "Ptr",  rescueGui.Hwnd
        , "UInt", 20             ; DWMWA_USE_IMMERSIVE_DARK_MODE
        , "Int*", val
        , "UInt", 4)

    ; uxtheme dark-mode private API: theme every child control (buttons, listview)
    ; with DarkMode_Explorer in dark, Explorer in light. This is the modern Win11 path.
    ApplyDarkModeToGui(rescueGui, themeState)
}

OnRescueRestoreSelected(*) {
    global rescueGui
    if (!IsObject(rescueGui))
        return
    LV := rescueGui.lv
    entries := rescueGui.entries

    ; Build a set of checked row indices for fast lookup
    checkedRows := Map()
    rowIdx := 0
    while (rowIdx := LV.GetNext(rowIdx, "C"))
        checkedRows[rowIdx] := true

    ; Iterate every row; checked => WinShow + Remove from file, unchecked => StashAlreadyHidden
    Loop entries.Length {
        idx := A_Index
        entry := entries[idx]
        if (checkedRows.Has(idx)) {
            RescueRestore(entry)
        } else {
            ; Unchecked: return to the tray. Entry stays in hidden.json (mirrors in-memory Groups).
            StashAlreadyHidden(entry)
        }
    }

    CloseRescue()
}

OnRescueRestoreAll(*) {
    global rescueGui
    if (!IsObject(rescueGui))
        return
    for entry in rescueGui.entries
        RescueRestore(entry)
    CloseRescue()
}

RescueRestore(entry) {
    ; Back to view; a window that cannot be shown now goes to the tray instead.
    if (ShowHiddenWindow(entry.hwnd, &hung)) {
        HiddenState_Remove(entry.hwnd)
        return
    }
    StashAlreadyHidden(entry)
    NotifyBlocked(entry.procName, "show", hung)
}

OnRescueCancel(*) {
    ; "Send All to Tray" semantics: every entry re-registers into the running tray.
    ; hidden.json is left alone - the entries already represent in-memory Groups state
    ; after this call. Also called for Esc / Close X.
    global rescueGui
    if (IsObject(rescueGui)) {
        for entry in rescueGui.entries {
            StashAlreadyHidden(entry)
        }
    }
    CloseRescue()
}

CloseRescue() {
    global rescueGui
    if (IsObject(rescueGui)) {
        try rescueGui.Destroy()
    }
    rescueGui := 0
}

;==============================================================================
; v1.0.7 dark-mode private uxtheme APIs - theme-aware native controls
;
; Replaces what was originally drafted as GDI BS_OWNERDRAW + WM_DRAWITEM owner-draw
; (15+ years dated; AHK silently dropped +0xB on AddButton; the path was a dead-end).
;
; Modern Win11 path: SetPreferredAppMode + AllowDarkModeForWindow + SetWindowTheme.
; This is the same engine File Explorer / Settings / Notepad++ / ShareX use to dark-
; theme native controls (buttons, ListView, checkbox, scrollbars). No painting, except
; the labels of checkboxes in the dark theme (see OnCheckboxDrawn); the OS handles the
; rendering, hover/pressed states, focus ring, and accessibility tree integration.
; Private uxtheme ordinals are technically undocumented but have been stable since
; Win10 1809 (Oct 2018); Windows itself relies on them.
;
; Ordinals reference (uxtheme.dll):
;   #132 ShouldAppsUseDarkMode (returns BOOL)
;   #133 AllowDarkModeForWindow(hwnd, allow)
;   #135 SetPreferredAppMode(mode)   ; 1=AllowDark, 2=ForceDark, 3=ForceLight, 4=Max
;        On Windows 10 1809 this is AllowDarkModeForApp(allow): see AppDarkModeValue
;   #136 FlushMenuThemes()           ; menus keep the colors they were first drawn in without it
;   #138 ShouldSystemUseDarkMode (returns BOOL)
;==============================================================================

WindowsBuild() => Integer(StrSplit(A_OSVersion, ".")[3])

UxthemeOrdinal(ordinal, build := 0) {
    ; Address of an unnamed uxtheme export, or 0. DllCall("uxtheme\#135") does not work: it
    ; looks for a function NAMED "#135". GetProcAddress takes the bare number instead.
    ; Before Windows 10 1809 these numbers are missing or belong to other functions.
    static addresses := Map()
    if ((build ? build : WindowsBuild()) < 17763)
        return 0
    if (!addresses.Has(ordinal)) {
        lib := DllCall("LoadLibraryW", "Str", "uxtheme.dll", "Ptr")
        addresses[ordinal] := lib ? DllCall("GetProcAddress", "Ptr", lib, "Ptr", ordinal, "Ptr") : 0
    }
    return addresses[ordinal]
}

AppDarkModeValue(themeStateLocal, build) {
    ; What ordinal 135 takes: yes or no on Windows 10 1809, a mode since 1903 (build 18362).
    dark := (themeStateLocal = "dark")
    if (build < 18362)
        return dark ? 1 : 0
    return dark ? 2 : 3     ; 2=ForceDark, 3=ForceLight
}

ApplyAppDarkMode(themeStateLocal) {
    ; Process-level mode. Affects menus, and controls created AFTER this call. Call once at
    ; startup and again on every theme toggle. An error here must not cut the startup short.
    if (fn := UxthemeOrdinal(135))
        try DllCall(fn, "Int", AppDarkModeValue(themeStateLocal, WindowsBuild()), "Int")
    if (fn := UxthemeOrdinal(136))
        try DllCall(fn)
}

ApplyDarkModeToGui(guiObj, themeStateLocal) {
    ; Window-level + per-control theme application. Used for live theme toggling on
    ; already-created Gui windows. Calls AllowDarkModeForWindow on the top-level, then
    ; SetWindowTheme("DarkMode_Explorer" or "Explorer") on each child control. Each call has
    ; its own try, so that one failing leaves the rest of the theme applied.
    if (!IsObject(guiObj))
        return

    allow := (themeStateLocal = "dark") ? 1 : 0
    if (fn := UxthemeOrdinal(133))
        try DllCall(fn, "Ptr", guiObj.Hwnd, "Int", allow, "Int")

    themeClass := (themeStateLocal = "dark") ? "DarkMode_Explorer" : "Explorer"
    for hwndKey, ctrl in guiObj {
        if (!IsObject(ctrl))
            continue
        try DllCall("uxtheme\SetWindowTheme"
            , "Ptr",  ctrl.Hwnd
            , "WStr", themeClass
            , "Ptr",  0)
        try DllCall("InvalidateRect", "Ptr", ctrl.Hwnd, "Ptr", 0, "Int", true)
    }

    ; Force an immediate non-client area repaint so the title-bar dark mode and child
    ; control re-theming take effect without waiting for the next user interaction.
    try DllCall("InvalidateRect", "Ptr", guiObj.Hwnd, "Ptr", 0, "Int", true)
}

OnCheckboxDrawn(wParam, lParam, msg, hwnd) {
    ; Windows draws the label of a themed checkbox in black, whatever color the control is given. So in the dark
    ; theme it is drawn once more over that one, in the color of the palette, as soon as Windows has drawn the
    ; checkbox (NM_CUSTOMDRAW). Everything else about the control stays as it is.
    static NM_CUSTOMDRAW := -12, CDDS_PREPAINT := 1, CDDS_POSTPAINT := 2, CDRF_NOTIFYPOSTPAINT := 0x10
    static BP_CHECKBOX := 3, CBS_UNCHECKEDNORMAL := 1, TS_DRAW := 2, WM_GETFONT := 0x31
    global aboutGui, themeState
    Critical(-1)        ; no message in between: a checkbox that is drawn while this runs would not come here
    if (!aboutGui || themeState != "dark" || NumGet(lParam, 16, "Int") != NM_CUSTOMDRAW)
        return
    ctrl := GuiCtrlFromHwnd(NumGet(lParam, "Ptr"))
    if (!ctrl || ctrl.Type != "CheckBox")
        return
    stage := NumGet(lParam, 24, "UInt")         ; NMCUSTOMDRAW (x64 layout)
    if (stage == CDDS_PREPAINT)
        return CDRF_NOTIFYPOSTPAINT             ; tell me when it is drawn
    if (stage != CDDS_POSTPAINT || !(theme := DllCall("uxtheme\GetWindowTheme", "Ptr", ctrl.Hwnd, "Ptr")))
        return
    hdc := NumGet(lParam, 32, "Ptr"), rect := Buffer(16, 0), box := Buffer(8, 0), zero := Buffer(8, 0)
    if (DllCall("uxtheme\GetThemePartSize", "Ptr", theme, "Ptr", hdc, "Int", BP_CHECKBOX, "Int", CBS_UNCHECKEDNORMAL, "Ptr", 0, "Int", TS_DRAW, "Ptr", box))
        return
    color := Integer("0x" GetThemePalette(themeState).checkbox)
    saved := DllCall("SaveDC", "Ptr", hdc)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", DllCall("SendMessageW", "Ptr", ctrl.Hwnd, "UInt", WM_GETFONT, "Ptr", 0, "Ptr", 0, "Ptr"))
    if (DllCall("GetTextExtentPoint32W", "Ptr", hdc, "Str", "0", "Int", 1, "Ptr", zero)) {
        DllCall("GetClientRect", "Ptr", ctrl.Hwnd, "Ptr", rect)
        NumPut("Int", NumGet(box, "Int") + NumGet(zero, "Int") // 2, rect)      ; Windows leaves half a "0" between the box and the label
        DllCall("SetBkMode", "Ptr", hdc, "Int", 1)              ; TRANSPARENT
        DllCall("SetTextColor", "Ptr", hdc, "UInt", (color & 0xFF) << 16 | color & 0xFF00 | color >> 16)   ; 0xBBGGRR
        DllCall("DrawTextW", "Ptr", hdc, "Str", ctrl.Text, "Int", -1, "Ptr", rect, "UInt", 0x24)            ; DT_SINGLELINE | DT_VCENTER
    }
    DllCall("RestoreDC", "Ptr", hdc, "Int", saved)
}

;==============================================================================
; v1.0.7 exit flow - confirmation dialog when tray-managed windows exist
;==============================================================================

ConfirmExitFromMenu(*) {
    global Groups, exitGui, themeState

    ; Count managed windows across all groups.
    totalWindows := 0
    for procName, group in Groups
        totalWindows += group.windows.Length
    totalWindows += RescueDialogEntries().Length    ; still waiting for an answer there

    ; If no windows in tray, exit immediately. No dialog needed.
    if (totalWindows == 0) {
        ExitApp()
        return
    }

    ; If a dialog is already open (double-click race), focus it instead of duplicating.
    countText := "You have " totalWindows " app window" (totalWindows == 1 ? "" : "s") " hidden in the tray."
    if (IsObject(exitGui)) {
        try exitGui.txtCount.Text := countText
        try exitGui.Show()
        return
    }

    ; Others may ask for these while the dialog is built, so exitGui gets it with them.
    dialog := Gui("+AlwaysOnTop +MinSize460x180", "Exit minimize-to-tray")
        , dialog.txtCount := 0, dialog.txtBody := 0, exitGui := dialog
    exitGui.OnEvent("Close",  (*) => CloseExitDialog())
    exitGui.OnEvent("Escape", (*) => CloseExitDialog())
    exitGui.MarginX := 18
    exitGui.MarginY := 16
    exitGui.SetFont("s10", "Segoe UI")

    txtCount := exitGui.AddText("xm w432", countText)
    bodyText := "Restore all before exiting or leave hidden? Hidden apps can't be recovered after log off or restart."
    txtBody := exitGui.AddText("xm w432", bodyText)

    btnRestore := exitGui.AddButton("xm w130 h32 Default", "&Restore && Exit")
    btnRestore.OnEvent("Click", (*) => DoExitWithChoice(true))
    btnLeave := exitGui.AddButton("x+10 yp w130 h32", "&Leave Hidden")
    btnLeave.OnEvent("Click", (*) => DoExitWithChoice(false))
    btnCancel := exitGui.AddButton("x+10 yp w130 h32", "&Cancel")
    btnCancel.OnEvent("Click", (*) => CloseExitDialog())

    exitGui.txtCount   := txtCount
    exitGui.txtBody    := txtBody
    exitGui.btnRestore := btnRestore
    exitGui.btnLeave   := btnLeave
    exitGui.btnCancel  := btnCancel

    ApplyThemeToExitDialog()

    exitGui.Show("AutoSize Center")
}

ApplyThemeToExitDialog() {
    global exitGui, themeState
    if (!IsObject(exitGui))
        return
    pal := GetThemePalette(themeState)
    try exitGui.BackColor := pal.bg
    if (IsObject(exitGui.txtCount))
        try exitGui.txtCount.Opt("c" pal.text)
    if (IsObject(exitGui.txtBody))
        try exitGui.txtBody.Opt("c" pal.text)

    ; DWM dark title bar
    val := (themeState = "dark") ? 1 : 0
    try DllCall("dwmapi\DwmSetWindowAttribute"
        , "Ptr",  exitGui.Hwnd
        , "UInt", 20
        , "Int*", val
        , "UInt", 4)

    ; uxtheme dark-mode private API: theme every child control with DarkMode_Explorer
    ApplyDarkModeToGui(exitGui, themeState)
}

DoExitWithChoice(restoreFirst) {
    global cleanupRestoreOnExit, exitGui
    cleanupRestoreOnExit := restoreFirst
    CloseExitDialog()
    ExitApp()
}

CloseExitDialog() {
    global exitGui
    if (IsObject(exitGui)) {
        try exitGui.Destroy()
    }
    exitGui := 0
}
