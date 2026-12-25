#Requires AutoHotkey v2.0
#Warn All, StdOut
; Regression tests for minimize-to-tray.ahk. Windows only; they move the mouse, press keys and open
; windows, so run them on a machine (or VM) nobody is using:
;
;   AutoHotkey64.exe /ErrorStdOut tests\run-tests.ahk [results-file]
;
; The app script is #Included, so the tests call its real functions in-process. The windows
; being hidden belong to a separate process (victim.ahk), as in real use. LOCALAPPDATA points
; at a scratch folder before the app initializes, so your own hidden-window state is not touched.
; Exit code: the number of failed tests. A test that checks nothing fails.

global T_RESULTS := A_Args.Length ? A_Args[1] : A_ScriptDir "\results.txt"
global T_SANDBOX := A_Temp "\mtt-tests-" ProcessExist()
global T_VICTIM  := A_ScriptDir "\victim.ahk"
global T_Checks := 0, T_Problems := [], T_Pids := [], T_KeysDown := []
global VK_SHIFT := 0x10, VK_CONTROL := 0x11, VK_ALT := 0x12, VK_ESCAPE := 0x1B, VK_Z := 0x5A, VK_LWIN := 0x5B, VK_F24 := 0x87
try FileDelete(T_RESULTS)
DirCreate(T_SANDBOX)
EnvSet("LOCALAPPDATA", T_SANDBOX)
OnError(T_OnError)

#Include ..\minimize-to-tray.ahk

T_RunAll()

T_RunAll() {
    tests := [
        Test_TitleBarHitTestUsesScreenCoordinates,
        Test_OnlyTheRealTitleBarOfWindowsTerminalCounts,
        Test_TitleBarIsFoundWhicheverWindowOwnsIt,
        Test_MiddleClickHidesTheWindowItWasOn,
        Test_MiddleClickWorksAfterTheAppWasBusy,
        Test_HoldingTheHotkeyHidesOneWindow,
        Test_HoldingTheDiagnosticKeysWritesOnce,
        Test_ShiftEscIsLeftToOtherPrograms,
        Test_HideAndRestoreRoundTrip,
        Test_SecondHideOfSameWindowIsNotCountedTwice,
        Test_ReshownWindowCanBeHiddenAgain,
        Test_ShellAndOwnWindowsAreNeverHidden,
        Test_WindowThatRefusesToHideGetsNoTrayEntry,
        Test_WindowThatCannotBeShownStaysInTray,
        Test_FrozenProgramDoesNotFreezeTheRestore,
        Test_FrozenProgramIsNotHidden,
        Test_FrozenProgramInTheRescueDialogGoesToTheTray,
        Test_FrozenProgramDoesNotFreezeTheExit,
        Test_ProgramIsFrozenFromTheFirstMomentOn,
        Test_MenuListsWindowsWithTheSameTitle,
        Test_MenuShowsAmpersandsInTitles,
        Test_RestoreAllSurvivesWindowsClosingMeanwhile,
        Test_ClosedWindowLeavesTheTray,
        Test_RescueDropsWindowsClosedWhileDialogOpen,
        Test_RescueRestoreAllKeepsWindowsHiddenMeanwhile,
        Test_RescueOffersAWindowWhoseProgramWasRenamed,
        Test_ExitRestoresWindowsWaitingInRescueDialog,
        Test_ExitKeepsRecordOfWindowsItCouldNotShow,
        Test_LeaveHiddenShowsWindowsThatCannotBeRecorded,
        Test_StateFileRoundTripsAwkwardTitles,
        Test_StateFileRoundTripsVeryLongTitles,
        Test_StateFileOfOlderVersionIsRead,
        Test_FailedStateReadDoesNotDropRecords,
        Test_LockedStateFileIsReadOnceItIsFree,
        Test_UnreadStateFileIsNeverOverwritten,
        Test_RecordsOfAnotherCopyAreKept,
        Test_RecordsAreSavedAfterTheFolderIsDeleted,
        Test_LoginTaskOfAnotherCopyIsLeftAlone,
        Test_LoginTaskNamesTheAccountOfTheUser,
        Test_UnreadableDateDoesNotStopTheStart,
        Test_TimeOfAHideIgnoresTheUsersCalendar,
        Test_UninstallKeepsTheListWhileAWindowStaysHidden,
        Test_HotkeysWaitForTheStartToFinish,
        Test_RestoreDuringHideDoesNotLoseTheWindow,
        Test_ExitWritesTheStateFileOnce,
        Test_MissingGroupIconIsAddedAgain,
        Test_IconThatAppearsLateIsUsed,
        Test_DiagLogIsCapped,
        Test_DiagLogIsCappedInAnyFolder,
        Test_IconExtractionDoesNotLeak,
        Test_ReopeningAboutKeepsItsThemeControls,
        Test_AboutOpensWithADamagedImage,
        Test_ThemeSwitchReachesEveryOpenDialog,
        Test_ThemePillTooltips,
        Test_DarkModeFunctionsAreFound,
        Test_DarkModeValueFitsTheWindowsBuild,
        Test_ExitDialogCountIsCurrent,
        Test_HelperResultIsParsed,
        Test_UpdateNoticeWithoutTheIconFile,
        Test_UpdateResultOnlyActsWhenAsked,
        Test_UpdateHelperThatCannotStartKeepsTheApp,
        Test_AnswerOfTheUpdateHelperIsTaken,
        Test_AnswerForAnotherCopyIsLeftAlone,
        Test_OldAnswerFilesAreDeleted,
        Test_FailedUpdateCheckIsLogged,
        Test_UpdateThatCouldNotBeInstalledIsReported,
    ]
    ; The app's own timers would run in the middle of a test.
    for timer in [DiagDiscoverAndStart, CheckForUpdateAsync, CheckUpdatesPeriodically]
        SetTimer(timer, 0)
    failed := 0
    for fn in tests {
        global T_Checks := 0, T_Problems := []
        T_Setup()
        try fn()
        catch as e
            T_Problems.Push("threw " Type(e) ": " e.Message " (line " e.Line ")")
        T_Teardown()
        if (!T_Checks)
            T_Problems.Push("checked nothing")
        if (T_Problems.Length)
            failed++
        T_Log((T_Problems.Length ? "FAIL " : "PASS ") fn.Name)
        for p in T_Problems
            T_Log("       " p)
    }
    T_Log(Format("{1} passed, {2} failed, 0 skipped, {3} total", tests.Length - failed, failed, tests.Length))
    global cleanupRestoreOnExit := false
    try DirDelete(T_SANDBOX, true)
    ExitApp(failed)
}

; ---- helpers -----------------------------------------------------------------
T_Log(line) {
    FileAppend(line "`n", T_RESULTS, "UTF-8-RAW")
}
T_OnError(e, mode) {
    ; An error in a timer or callback thread: record it instead of blocking on a dialog.
    T_Problems.Push("unhandled " Type(e) ": " e.Message " (line " e.Line ")")
    return 1
}
Check(cond, what) {
    global T_Checks += 1
    if (!cond)
        T_Problems.Push(what)
}
Eq(actual, expected, what) => Check(actual == expected, what ": expected <" expected ">, got <" actual ">")
Visible(hwnd) => DllCall("IsWindowVisible", "Ptr", hwnd) ? 1 : 0
T_Setup() {
    Groups.Clear()
    HiddenState_AtomicWrite(JsonEncodeHiddenState([]))
    T_ForgetRecords()
    HiddenState_Save([])
}
T_Teardown() {
    global T_Pids
    while (T_KeysDown.Length)
        T_KeyUp(T_KeysDown[T_KeysDown.Length])
    try CloseRescue()
    for pid in T_Pids {
        try ProcessClose(pid)
        ProcessWaitClose(pid)
    }
    T_Pids := []
    Sleep(50)
    for name, group in Groups
        ShellNotifyDelete(group.trayUid)
    Groups.Clear()
}
Victim(mode, x, y, titles*) => VictimOf(A_AhkPath, mode, x, y, titles)
VictimOf(program, mode, x, y, titles) {
    ; Start a victim process and return its window handles, in title order.
    cmd := Format('"{1}" "{2}" {3} {4} {5}', program, T_VICTIM, mode, x, y)
    for t in titles
        cmd .= ' "' t '"'
    Run(cmd, , , &pid)
    T_Pids.Push(pid)
    Loop {
        hwnds := [], seen := Map()
        for t in titles {
            for h in WinGetList("ahk_pid " pid) {
                if (!seen.Has(h) && WinGetTitle(h) == t && Visible(h)) {
                    seen[h] := true
                    hwnds.Push(h)
                    break
                }
            }
        }
        if (hwnds.Length == titles.Length)
            break
        if (!ProcessExist(pid))
            throw Error("victim process ended before its windows appeared")
        Sleep(20)
    }
    Sleep(100)
    return hwnds
}
T_Wait(condition, what) {
    ; Wait for something that comes by itself. Gives up after a minute, so that the run goes on.
    Loop 3000 {
        if (condition())
            break
        Sleep(20)
    }
    Check(condition(), what)
}
T_PointAt(x, y, hwnd, onChild := false) {
    ; Put the cursor there, and make sure that it is over that window and over a child of it or not.
    WinActivate(hwnd)
    DllCall("SetCursorPos", "Int", x, "Int", y)
    Sleep(50)
    MouseGetPos(, , &under, &child, 3)
    Eq(under, hwnd, "test setup: window under the cursor")
    Eq(child ? 1 : 0, onChild ? 1 : 0, "test setup: a child window under the cursor")
}
T_PointAtTitle(hwnd) {
    WinGetPos(&x, &y, &w, , hwnd)
    T_PointAt(x + w // 2, y + 12, hwnd)
}
; The app's hotkeys run in this process, on top of the test, which goes on only when they have
; returned. While one of them waits for its key to come up, a timer or another hotkey still runs,
; so in those tests one of these presses the keys, looks at the result and lets go of the keys.
T_KeyDown(vk) {
    T_KeysDown.Push(vk)
    T_SendKey(vk, 0)
}
T_KeyUp(vk) {
    i := T_KeysDown.Length
    while (i >= 1) {
        if (T_KeysDown[i] == vk)
            T_KeysDown.RemoveAt(i)
        i--
    }
    T_SendKey(vk, 2)    ; KEYEVENTF_KEYUP
}
T_SendKey(vk, flags) {
    scan := DllCall("MapVirtualKeyW", "UInt", vk, "UInt", 0, "UInt")
    DllCall("keybd_event", "UChar", vk, "UChar", scan, "UInt", flags | (vk = VK_LWIN ? 1 : 0), "Ptr", 0)    ; 1 = KEYEVENTF_EXTENDEDKEY
}
T_AfterTheKeys(modifiers, action) {
    ; Call action once the app has seen every key sent so far. Hotkeys arrive in the order of the
    ; key presses, so one more of them, which only this uses, comes after all the others.
    ; modifiers: those that are down now.
    Hotkey(modifiers "F24", Arrived, "On")
    T_KeyDown(VK_F24)
    T_KeyUp(VK_F24)

    Arrived(name) {
        Hotkey(name, "Off")
        action()
    }
}
Only() {
    ; The single tracked group (every victim runs under the same process name).
    for name, group in Groups
        return group
    return { windows: [], trayUid: 0 }
}
OnlyName() {
    for name, group in Groups
        return name
    return ""
}
Tracked() {
    n := 0
    for name, group in Groups
        n += group.windows.Length
    return n
}
ClickTray(event) => OnTrayMessage(Only().trayUid, event, WM_TRAYCALLBACK, scriptGuiHwnd)
SavedHwnds() {
    out := Map()
    for e in HiddenState_Read()
        out[e.hwnd] := true
    return out
}

; ---- tests -------------------------------------------------------------------
Test_TitleBarHitTestUsesScreenCoordinates() {
    other  := Victim("plain", 40, 420, "mtt active elsewhere")[1]
    target := Victim("plain", 420, 160, "mtt hit target")[1]
    WinActivate(other)
    WinWaitActive(other)
    WinGetPos(&x, &y, &w, &h, target)
    DllCall("SetCursorPos", "Int", x + w // 2, "Int", y + 12)
    Sleep(50)
    MouseGetPos(, , &under)
    Eq(under, target, "test setup: window under the cursor")
    Check(MouseOverTitleBar(), "cursor on the title bar of an inactive window is not recognized")
    WinActivate(target)
    WinWaitActive(target)
    Check(MouseOverTitleBar(), "cursor on the title bar of the active window is not recognized")
    DllCall("SetCursorPos", "Int", x + w // 2, "Int", y + h // 2)
    Sleep(50)
    Check(!MouseOverTitleBar(), "cursor in the middle of the window counts as title bar")
}
Test_OnlyTheRealTitleBarOfWindowsTerminalCounts() {
    ; Its top window calls every spot a title bar.
    w := Victim("island", 420, 160, "mtt terminal")[1]
    WinGetClientPos(&x, &y, &width, &height, w)
    T_PointAt(x + width // 4, y + height // 2, w)
    Check(!MouseOverTitleBar(), "a spot inside the window, where only the top window says so, counts as title bar")
    T_PointAt(x + width * 3 // 4, y + height // 2, w, true)
    Check(MouseOverTitleBar(), "the empty part of the tab bar, a child window, is not recognized")
    T_PointAtTitle(w)
    Check(MouseOverTitleBar(), "a title bar outside the client area is not recognized")
}
Test_TitleBarIsFoundWhicheverWindowOwnsIt() {
    for kind, what in Map("frame", "a child that says no over a top window that says yes (Settings)"
                        , "frame32", "a child of a 32-bit program that says transparent over a top window that says yes"
                        , "scaffold", "a child that says yes over a top window that says no (File Explorer)"
                        , "nested", "a transparent child of a 32-bit program over a child that says yes") {
        w := Victim(kind, 60 + A_Index * 60, 60 + A_Index * 60, "mtt " kind)[1]
        WinGetClientPos(&x, &y, &width, &height, w)
        T_PointAt(x + width * 3 // 4, y + height // 2, w, true)
        Check(MouseOverTitleBar(), "not recognized: " what)
    }
}
Test_MiddleClickHidesTheWindowItWasOn() {
    ; The mouse can have moved on by the time the click is handled.
    clicked := Victim("plain", 420, 160, "mtt clicked")[1]
    other   := Victim("plain", 40, 420, "mtt moved to")[1]
    T_PointAtTitle(clicked)
    Check(MouseOverTitleBar(), "test setup: the title bar is not recognized")
    T_PointAtTitle(other)
    MinimizeUnderCursor()
    Eq(Visible(clicked), 0, "the clicked window is visible")
    Eq(Visible(other), 1, "the window the mouse moved to is visible")

    ; A title bar of a window that lies inside another one without being marked as its child: the
    ; outer one is hidden. At 0,0 the inner one is in sight whether Windows places it by the
    ; screen or by the outer window.
    outer := Victim("inside", 0, 0, "mtt outer")[1]
    inner := DllCall("FindWindowExW", "Ptr", outer, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
    WinActivate(outer)
    WinGetPos(&x, &y, &width, &height, inner)
    DllCall("SetCursorPos", "Int", x + width // 2, "Int", y + height // 2)
    Sleep(50)
    MouseGetPos(, , &under)
    Eq(under, inner, "test setup: the inner window is under the cursor and counts as a top window")
    Check(MouseOverTitleBar(), "the title bar of the inner window is not recognized")
    MinimizeUnderCursor()
    Eq(Visible(outer), 0, "the outer window is visible")
}
Test_MiddleClickWorksAfterTheAppWasBusy() {
    ; Windows drops a mouse hook that answers too late too often. Nobody answers while this thread
    ; is blocked, as in a slow file or shell call: it is, until the other process has clicked 12
    ; times and is gone.
    busy  := Victim("plain", 420, 160, "mtt clicked while busy")[1]
    after := Victim("plain", 40, 420, "mtt clicked after that")[1]
    T_PointAtTitle(busy)
    clicks := '"' A_AhkPath '" "' T_VICTIM '" click '
    Run(clicks "12 0", , , &pid)
    clicker := DllCall("OpenProcess", "UInt", 0x00100000, "Int", 0, "UInt", pid, "Ptr")    ; SYNCHRONIZE
    DllCall("WaitForSingleObject", "Ptr", clicker, "UInt", 0xFFFFFFFF)
    DllCall("CloseHandle", "Ptr", clicker)
    try {
        T_PointAtTitle(after)
        RunWait(clicks "1 0")
        T_Wait(() => !Visible(after), "a middle-click on a title bar does nothing any more")
    } finally {
        Suspend(true), Suspend(false)       ; sets the hook again if it is gone
    }
}
Test_HoldingTheHotkeyHidesOneWindow() {
    w := Victim("plain", 100, 100, "mtt held 1", "mtt held 2", "mtt held 3", "mtt held 4")
    presses := 0, ticks := 0, whileHeld := -1, handled := false
    T_KeyDown(VK_LWIN), T_KeyDown(VK_SHIFT)
    SetTimer(HoldZ, 40)
    while (whileHeld < 0)
        Sleep(10)
    Eq(whileHeld, 1, "windows hidden by one press, held down")

    T_Wait(OursInFront, "test setup: no window of the test comes to the front")
    T_KeyDown(VK_Z), T_KeyUp(VK_Z)
    T_AfterTheKeys("#+", () => handled := true)
    while (!handled)
        Sleep(10)
    Eq(Hidden(), 2, "windows hidden after a second press")

    HoldZ() {
        ticks++
        if (Hidden() > 1 || presses >= 10 || ticks > 750) {     ; 750: the hotkey does nothing at all
            SetTimer(HoldZ, 0)
            T_AfterTheKeys("#+", LetGo)
        } else if (OursInFront() && (presses = 0 || Hidden() = 1)) {
            T_KeyDown(VK_Z)
            presses++
        }
    }
    LetGo() {
        T_KeyUp(VK_Z)
        whileHeld := Hidden()
    }
    Hidden() {
        n := 0
        for hwnd in w
            n += Visible(hwnd) ? 0 : 1
        return n
    }
    OursInFront() {
        ; Only the test's own windows may be hidden. Brings one to the front when none is there.
        for hwnd in w {
            if (Visible(hwnd) && WinActive(hwnd))
                return true
        }
        for hwnd in w {
            if (Visible(hwnd)) {
                WinActivate(hwnd)
                return WinActive(hwnd) != 0
            }
        }
        return false
    }
}
Test_HoldingTheDiagnosticKeysWritesOnce() {
    w := Victim("plain", 100, 100, "mtt diagnosed")[1]
    WinActivate(w)
    WinWaitActive(w)
    saved := ClipboardAll()
    A_Clipboard := "before"
    presses := 0, ticks := 0, written := "", afterwards := "", done := false
    try {
        T_KeyDown(VK_CONTROL), T_KeyDown(VK_ALT), T_KeyDown(VK_LWIN)
        SetTimer(HoldZ, 40)
        while (!done)
            Sleep(10)
    } finally {
        A_Clipboard := saved
    }
    Eq(SubStr(written, 1, 27), "minimize-to-tray diagnostic", "start of the text on the clipboard")
    Eq(afterwards, "marker", "clipboard while the keys are still held")

    HoldZ() {
        if (presses = 1 && written = "") {
            text := A_Clipboard
            if (text = "before" && ++ticks < 250)       ; 250: the hotkey does nothing at all
                return
            written := text
            A_Clipboard := "marker"
        }
        if (presses <= 10) {
            T_KeyDown(VK_Z)
            presses++
        } else {
            SetTimer(HoldZ, 0)
            T_AfterTheKeys("^!#", LetGo)
        }
    }
    LetGo() {
        afterwards := A_Clipboard
        T_KeyUp(VK_Z)
        done := true
    }
}
Test_ShiftEscIsLeftToOtherPrograms() {
    ; It opens the task manager of Chrome and Edge.
    w := Victim("plain", 100, 100, "mtt gets the key")[1]
    WinActivate(w)
    WinWaitActive(w)
    saved := ClipboardAll()
    A_Clipboard := "marker"
    handled := false
    try {
        T_KeyDown(VK_SHIFT), T_KeyDown(VK_ESCAPE), T_KeyUp(VK_ESCAPE)
        T_AfterTheKeys("+", () => handled := true)
        while (!handled)
            Sleep(10)
        Eq(A_Clipboard, "marker", "clipboard after Shift+Esc")
    } finally {
        A_Clipboard := saved
    }
}
Test_HideAndRestoreRoundTrip() {
    w := Victim("plain", 100, 100, "mtt one", "mtt two")
    HideAndStash(w[1]), HideAndStash(w[2])
    Eq(Visible(w[1]) + Visible(w[2]), 0, "visible after hide")
    Eq(Tracked(), 2, "tracked windows")
    Eq(SavedHwnds().Count, 2, "windows in the state file")
    ClickTray(WM_LBUTTONUP)
    Eq(Visible(w[2]), 1, "last hidden window after one click")
    Eq(Visible(w[1]), 0, "first hidden window after one click")
    ClickTray(WM_LBUTTONUP)
    Eq(Visible(w[1]), 1, "first hidden window after two clicks")
    Eq(Groups.Count, 0, "tray groups left")
    Eq(SavedHwnds().Count, 0, "windows left in the state file")
}
Test_SecondHideOfSameWindowIsNotCountedTwice() {
    w := Victim("plain", 100, 100, "mtt twice")
    HideAndStash(w[1]), HideAndStash(w[1])
    Eq(Tracked(), 1, "tracked windows")
    ClickTray(WM_LBUTTONUP)
    Eq(Groups.Count, 0, "tray groups left after restoring the only window")
}
Test_ReshownWindowCanBeHiddenAgain() {
    ; An app can show its own window again (a second launch, a notification click).
    w := Victim("plain", 100, 100, "mtt reshown")
    HideAndStash(w[1])
    WinShow(w[1])
    HideAndStash(w[1])
    Eq(Visible(w[1]), 0, "visible after the second hide")
    Eq(Tracked(), 1, "tracked windows")
}
Test_ShellAndOwnWindowsAreNeverHidden() {
    shellWin := Victim("shell", 100, 100, "mtt fake desktop")[1]
    Eq(WinGetClass(shellWin), "WorkerW", "test setup: class")
    HideAndStash(shellWin)
    Eq(Visible(shellWin), 1, "desktop window visible")
    own := Gui(, "mtt own window")
    own.Show("x50 y50 w200 h100")
    HideAndStash(own.Hwnd)
    Eq(Visible(own.Hwnd), 1, "own window visible")
    own.Destroy()
    Eq(Tracked(), 0, "tracked windows")
}
Test_WindowThatRefusesToHideGetsNoTrayEntry() {
    w := Victim("nohide", 100, 100, "mtt unhidable")
    HideAndStash(w[1])
    Eq(Visible(w[1]), 1, "test setup: still visible")
    Eq(Groups.Count, 0, "tray groups for a window that is still on screen")
    Eq(SavedHwnds().Count, 0, "windows in the state file")
}
Test_WindowThatCannotBeShownStaysInTray() {
    w := Victim("noshow", 100, 100, "mtt unshowable")
    HideAndStash(w[1])
    Eq(Visible(w[1]), 0, "test setup: hidden")
    said := T_RescueLog(() => ClickTray(WM_LBUTTONUP))
    Check(InStr(said, "Windows refused to show a window of "), "log: " said)
    Eq(Tracked(), 1, "tracked windows after a failed click restore")
    RestoreAll(OnlyName())
    Eq(Tracked(), 1, "tracked windows after a failed Restore All")
    RestoreSpecific(OnlyName(), w[1])
    Eq(Tracked(), 1, "tracked windows after a failed menu restore")
    Eq(SavedHwnds().Count, 1, "windows in the state file")
}
T_Freeze(hwnd) {
    DllCall("PostMessageW", "Ptr", hwnd, "UInt", 0x8001, "Ptr", 0, "Ptr", 0)
    T_Wait(() => T_FrozenState(hwnd) == 1, "test setup: the program did not freeze")
}
T_FrozenState(hwnd) => DllCall("GetPropW", "Ptr", hwnd, "Str", "mtt-test-frozen", "Ptr")    ; 1 = frozen, 2 = no longer
T_Wake(hwnd) {
    wakeEvent := DllCall("OpenEventW", "UInt", 2, "Int", 0, "Str", "mtt-test-wake-" WinGetPID(hwnd), "Ptr")   ; EVENT_MODIFY_STATE
    DllCall("SetEvent", "Ptr", wakeEvent)
    DllCall("CloseHandle", "Ptr", wakeEvent)
}
T_RescueLog(action) {
    ; What action writes to rescue.log. The text of a notification about a frozen program goes there too.
    global RESCUE_LOG_FILE
    return T_WrittenTo(&RESCUE_LOG_FILE, action)
}
T_DiagLog(action) {
    global DIAG_LOG_FILE
    return T_WrittenTo(&DIAG_LOG_FILE, action)
}
T_WrittenTo(&logVar, action) {
    logFile := logVar, written := T_SANDBOX "\one-action.log"
    try FileDelete(written)
    logVar := written
    try
        action()
    finally
        logVar := logFile
    return FileExist(written) ? FileRead(written, "UTF-8") : ""
}
Test_FrozenProgramDoesNotFreezeTheRestore() {
    w := Victim("hang", 100, 100, "mtt frozen in the tray")[1]
    HideAndStash(w)
    Eq(Visible(w), 0, "test setup: hidden")
    T_Freeze(w)
    said := T_RescueLog(RestoreInEveryWay)
    Eq(T_FrozenState(w), 1, "the program was still frozen when the clicks had returned (2 = they waited for it)")
    Eq(Visible(w), 0, "visible while the program is frozen")
    Eq(Tracked(), 1, "tracked windows")
    Check(SavedHwnds().Has(w), "the window lost its record")
    StrReplace(said, " is not responding. Its window will come back when the app responds again.", , , &notices)
    Eq(notices, 3, "notices about a frozen program")
    Check(!InStr(said, "refused"), "log: " said)

    T_Wake(w)
    T_Wait(() => Visible(w), "the window did not come back by itself")
    ClickTray(WM_LBUTTONUP)
    Eq(Groups.Count, 0, "tray groups after one more click")
    Eq(SavedHwnds().Count, 0, "windows in the state file")

    RestoreInEveryWay() {
        ClickTray(WM_LBUTTONUP)
        RestoreAll(OnlyName())
        RestoreSpecific(OnlyName(), w)
    }
}
Test_FrozenProgramIsNotHidden() {
    w := Victim("hang", 100, 100, "mtt frozen on screen")[1]
    T_Freeze(w)
    said := T_RescueLog(() => HideAndStash(w))
    Eq(T_FrozenState(w), 1, "the program was still frozen when the hide had returned (2 = it waited for it)")
    Eq(Visible(w), 1, "visible")
    Eq(Groups.Count, 0, "tray groups")
    Eq(SavedHwnds().Count, 0, "windows in the state file")
    Check(InStr(said, " is not responding, so its window cannot be hidden now."), "log: " said)
}
Test_FrozenProgramInTheRescueDialogGoesToTheTray() {
    w := Victim("hang", 100, 100, "mtt frozen orphan")[1]
    T_Orphan([w])
    T_Freeze(w)
    said := T_RescueLog(OnRescueRestoreAll)
    Eq(T_FrozenState(w), 1, "the program was still frozen when Restore All had returned (2 = it waited for it)")
    Eq(Tracked(), 1, "tracked windows")
    Check(SavedHwnds().Has(w), "the window lost its record")
    Check(InStr(said, " is not responding. "), "log: " said)
}
Test_FrozenProgramDoesNotFreezeTheExit() {
    w := Victim("hang", 100, 100, "mtt frozen at exit")[1]
    HideAndStash(w)
    T_Freeze(w)
    T_Exit()
    Eq(T_FrozenState(w), 1, "the program was still frozen when the exit was done (2 = it waited for it)")
    Check(SavedHwnds().Has(w), "a window that is still hidden lost its record")
    T_Wake(w)
    T_Wait(() => Visible(w), "the window did not come back by itself")
}
Test_ProgramIsFrozenFromTheFirstMomentOn() {
    ; Ask without a pause until Windows counts the program as frozen, after 5 seconds. It does so
    ; in the middle of one of these questions, and then refuses that one instead of letting it run out.
    w := Victim("hang", 100, 100, "mtt frozen")[1]
    Check(!NotResponding(w), "a healthy program counts as frozen")
    T_Freeze(w)
    Loop {
        yes := NotResponding(w)
        if (T_FrozenState(w) != 1)
            break
        Check(yes, "question " A_Index ": a frozen program counts as healthy")
    } until (DllCall("IsHungAppWindow", "Ptr", w))
    Eq(T_FrozenState(w), 1, "test setup: still frozen when Windows counts it as frozen")
    Check(NotResponding(w), "a program that Windows counts as frozen counts as healthy")
    T_Wake(w)
    T_Wait(() => !NotResponding(w), "a program that responds again counts as frozen")
}
Test_MenuListsWindowsWithTheSameTitle() {
    w := Victim("plain", 100, 100, "Untitled", "Untitled", "Restore &All")
    for h in w
        HideAndStash(h)
    m := BuildGroupMenu(OnlyName())
    ; three windows, a separator, Restore All, Close All
    Eq(DllCall("GetMenuItemCount", "Ptr", m.Handle), 6, "menu items")
}
Test_MenuShowsAmpersandsInTitles() {
    w := Victim("plain", 100, 100, "Salt & Pepper")
    HideAndStash(w[1])
    m := BuildGroupMenu(OnlyName())
    buf := Buffer(400, 0)
    DllCall("GetMenuStringW", "Ptr", m.Handle, "UInt", 0, "Ptr", buf, "Int", 199, "UInt", 0x400)
    Eq(StrGet(buf, "UTF-16"), "Salt && Pepper", "menu text")
}
Test_RestoreAllSurvivesWindowsClosingMeanwhile() {
    w := Victim("closeothers", 100, 100, "mtt a", "mtt b", "mtt c")
    for h in w
        HideAndStash(h)
    Eq(Tracked(), 3, "test setup: tracked")
    RestoreAll(OnlyName())
    Eq(Visible(w[3]), 1, "the window restored first")
    Eq(Groups.Count, 0, "tray groups left")
}
Test_ClosedWindowLeavesTheTray() {
    w := Victim("plain", 100, 100, "mtt stays", "mtt closes")
    HideAndStash(w[1]), HideAndStash(w[2])
    WinClose(w[2])
    Loop 100 {
        if (Tracked() == 1)
            break
        Sleep(20)
    }
    Eq(Tracked(), 1, "tracked windows")
    Eq(SavedHwnds().Count, 1, "windows in the state file")
}
T_Orphan(hwnds) {
    ; Leave the windows as a crashed session would: hidden, on file, in no group.
    for h in hwnds
        HideAndStash(h)
    ShellNotifyDelete(Only().trayUid)
    Groups.Clear()
    RescueOrphanedWindows()
    Check(IsObject(rescueGui), "test setup: rescue dialog did not open")
}
Test_RescueDropsWindowsClosedWhileDialogOpen() {
    w := Victim("plain", 100, 100, "mtt orphan 1", "mtt orphan 2")
    T_Orphan(w)
    WinClose(w[2])
    WinWaitClose(w[2])
    OnRescueCancel()
    Eq(Tracked(), 1, "tracked windows")
    Eq(SavedHwnds().Count, 1, "windows in the state file")
}
Test_RescueRestoreAllKeepsWindowsHiddenMeanwhile() {
    w := Victim("plain", 100, 100, "mtt orphan", "mtt hidden later")
    T_Orphan([w[1]])
    HideAndStash(w[2])
    OnRescueRestoreAll()
    Eq(Visible(w[1]), 1, "orphan visible")
    Check(SavedHwnds().Has(w[2]), "the window hidden while the dialog was open lost its record")
}
Test_RescueOffersAWindowWhoseProgramWasRenamed() {
    ; Windows goes on reporting the old path of a running program, so the window is still known by it.
    was := T_SANDBOX "\old-name.exe", now := T_SANDBOX "\new-name.exe"
    FileCopy(A_AhkPath, was)
    w := VictimOf(was, "plain", 100, 100, ["mtt renamed program"])
    HideAndStash(w[1])
    FileMove(was, now)
    ShellNotifyDelete(Only().trayUid)
    Groups.Clear()
    RescueOrphanedWindows()
    Check(IsObject(rescueGui), "the rescue dialog did not open")
    OnRescueRestoreAll()
    Eq(Visible(w[1]), 1, "visible after Restore All")
}
Test_ExitRestoresWindowsWaitingInRescueDialog() {
    w := Victim("plain", 100, 100, "mtt orphan at exit")
    T_Orphan(w)
    T_Exit()
    Eq(Visible(w[1]), 1, "orphan visible after exit")
}
Test_ExitKeepsRecordOfWindowsItCouldNotShow() {
    w := Victim("noshow", 100, 100, "mtt unshowable at exit")
    HideAndStash(w[1])
    T_Exit()
    Eq(Visible(w[1]), 0, "test setup: still hidden")
    Check(SavedHwnds().Has(w[1]), "a window that is still hidden lost its record")
}
Test_LeaveHiddenShowsWindowsThatCannotBeRecorded() {
    global HIDDEN_STATE_FILE, cleanupRestoreOnExit
    w := Victim("plain", 100, 100, "mtt leave hidden")
    HideAndStash(w[1])
    stateFile := HIDDEN_STATE_FILE
    cleanupRestoreOnExit := false
    T_Exit()
    Eq(Visible(w[1]), 0, "visible after Leave Hidden with a good state file")
    HIDDEN_STATE_FILE := T_SANDBOX "\no such folder\hidden.json"
    RegisterTrayGroup(w[1], "again.exe", A_AhkPath)
    T_Exit()
    HIDDEN_STATE_FILE := stateFile
    cleanupRestoreOnExit := true
    Eq(Visible(w[1]), 1, "visible after Leave Hidden with nowhere to record it")
}
T_Exit() {
    ; Cleanup() is the OnExit handler. Keep what later tests need: the destroy hook, and this
    ; thread's own settings.
    global hWinEventHook
    hook := hWinEventHook, hWinEventHook := 0
    wasCritical := A_IsCritical, winDelay := A_WinDelay
    Cleanup("Menu", 0)
    Critical(wasCritical)
    SetWinDelay(winDelay)
    hWinEventHook := hook
}
Test_StateFileRoundTripsAwkwardTitles() {
    titles := ['[3] "quoted" {x} \path\', "tab`tand`nnewline", Chr(0x4F60) Chr(0x597D) " \n", '","pid":99,"x":"']
    for i, t in titles
        HiddenState_Append({ hwnd: 1000 + i, pid: 7, procName: "app.exe", procPath: "C:\a b\app.exe", appPath: "C:\a b\app.exe", title: t })
    back := HiddenState_Read()
    Eq(back.Length, titles.Length, "entries")
    for i, e in back {
        Eq(e.title, titles[i], "title " i)
        Eq(e.pid, 7, "pid " i)
    }
}
Test_StateFileRoundTripsVeryLongTitles() {
    ; A web page can give its window such a title.
    titles := [T_Repeat("a", 10000), T_Repeat('"', 5000), T_Repeat("\", 5000)]
    for i, t in titles {
        entry := T_Record(1000 + i)
        entry.title := t
        HiddenState_Append(entry)
        back := HiddenState_Read(&complete)
        Check(complete, "the file cannot be read after title " i)
        Eq(back.Length, i, "entries after title " i)
        if (back.Length == i)
            Check(back[i].title == t, "title " i " came back changed, with " StrLen(back[i].title) " characters")
    }

    ; Written by an older version, which could not read it back.
    entry := T_Record(5)
    entry.title := titles[2], entry.hiddenAt := "2026-01-01T00:00:00Z"
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState([entry])), "test setup: the file was not written")
    T_ForgetRecords()
    HiddenState_Append(T_Record(6))
    Eq(T_SavedList(), "5 6", "records after one was added to such a file")
}
T_Repeat(text, times) {
    out := ""
    Loop times
        out .= text
    return out
}
Test_StateFileOfOlderVersionIsRead() {
    e := JsonDecodeHiddenState('{"version":1,"windows":[{"hwnd":5,"pid":6,"procName":"a.exe","procPath":"C:\\a.exe","title":"t","hiddenAt":"2026-01-01T00:00:00Z"}]}')
    Eq(e.Length, 1, "entries")
    Eq(e[1].appPath, "C:\a.exe", "appPath")
}
Test_FailedStateReadDoesNotDropRecords() {
    w := Victim("plain", 100, 100, "mtt first", "mtt second")
    HideAndStash(w[1])
    FileDelete(HIDDEN_STATE_FILE)
    HideAndStash(w[2])
    Eq(SavedHwnds().Count, 2, "windows in the state file")
}
Test_LockedStateFileIsReadOnceItIsFree() {
    HiddenState_Append(T_Record(5))
    T_ForgetRecords()
    held := FileOpen(HIDDEN_STATE_FILE, "r -rwd")
    Eq(HiddenState_Records().Length, 0, "test setup: records while the file is locked")
    held.Close()
    Eq(HiddenState_Records().Length, 1, "records once the file is free")
    T_ForgetRecords()
    held := FileOpen(HIDDEN_STATE_FILE, "r -rwd")
    SetTimer(() => held.Close(), -80)
    Eq(HiddenState_Records().Length, 1, "records when the file is locked for a moment")
}
Test_UnreadStateFileIsNeverOverwritten() {
    HiddenState_Append(T_Record(5))
    T_ForgetRecords()
    held := FileOpen(HIDDEN_STATE_FILE, "r -rwd")
    HiddenState_Append(T_Record(6))
    Eq(HiddenState_Records().Length, 1, "records known while the file is locked")
    held.Close()
    HiddenState_Append(T_Record(7))
    saved := SavedHwnds()
    for hwnd in [5, 6, 7]
        Check(saved.Has(hwnd), "record " hwnd " is not in the file")

    ; Free again only between reading the records and saving them.
    T_ForgetRecords()
    held := FileOpen(HIDDEN_STATE_FILE, "r -rwd")
    entries := HiddenState_Records()
    Eq(entries.Length, 0, "test setup: records while the file is locked")
    held.Close()
    Check(HiddenState_Save(entries), "not saved")
    Eq(SavedHwnds().Count, 3, "records in the file")
}
Test_RecordsOfAnotherCopyAreKept() {
    ; Another running copy of the app, from another folder, uses the same file.
    HiddenState_Append(T_Record(5))
    T_OtherCopyWrites(5, 8)
    HiddenState_Append(T_Record(6))
    Eq(T_SavedList(), "5 6 8", "records after this copy added one")
    HiddenState_Remove(5)
    Eq(T_SavedList(), "6 8", "records after this copy removed one")
    ; Windows can give the handle of a closed window to a new one, which the other copy then hides.
    T_OtherCopyWrites(5, 6, 8)
    HiddenState_Append(T_Record(7))
    Eq(T_SavedList(), "5 6 7 8", "records after the other copy used a number again")
    T_OtherCopyWrites(5, 6, 7)
    HiddenState_Remove(6)
    Eq(T_SavedList(), "5 7", "records after the other copy removed one")
}
T_OtherCopyWrites(hwnds*) {
    entries := []
    for hwnd in hwnds {
        entry := T_Record(hwnd)
        entry.hiddenAt := "2026-01-01T00:00:00Z"
        entries.Push(entry)
    }
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(entries)), "test setup: the other copy's write")
}
T_SavedList() {
    list := ""
    for hwnd in SavedHwnds()
        list .= (list = "" ? "" : " ") hwnd
    return list
}
Test_RecordsAreSavedAfterTheFolderIsDeleted() {
    ; Uninstalling another copy deletes the folder.
    HiddenState_Append(T_Record(5))
    DirDelete(APP_DATA_DIR, true)
    HiddenState_Append(T_Record(6))
    Eq(T_SavedList(), "5 6", "records")
}
Test_LoginTaskOfAnotherCopyIsLeftAlone() {
    global SCHED_TASK_NAME
    appTask := SCHED_TASK_NAME
    SCHED_TASK_NAME := "minimize-to-tray-test"
    try {
        for path, expected in Map(A_ScriptFullPath, "0 1", A_AhkPath, "0 0", T_SANDBOX "\gone.exe", "1 1") {
            T_LoginTask(path)
            Eq(LoginTaskNeedsUpdate(false) " " LoginTaskNeedsUpdate(true), expected, "normal and elevated, task for " path)
        }
    } finally {
        svc := ComObject("Schedule.Service")
        svc.Connect()
        try svc.GetFolder("\").DeleteTask(SCHED_TASK_NAME, 0)
        SCHED_TASK_NAME := appTask
    }
}
Test_LoginTaskNamesTheAccountOfTheUser() {
    out := T_SANDBOX "\whoami.txt"
    RunWait(A_ComSpec ' /c whoami.exe /user /fo csv /nh > "' out '"', , "Hide")
    Check(RegExMatch(FileRead(out), '"(S-1-[\d-]+)"\s*$', &found), "test setup: whoami names no account: " FileRead(out))
    Eq(UserSid(), found ? found[1] : "", "account")

    ; Windows takes the account in that form. The task is off and is deleted at once.
    svc := ComObject("Schedule.Service")
    svc.Connect()
    task := svc.NewTask(0)
    task.Settings.Enabled := false
    trigger := task.Triggers.Create(9)      ; TASK_TRIGGER_LOGON
    trigger.UserId := UserSid()
    task.Actions.Create(0).Path := A_WinDir "\System32\cmd.exe"
    try {
        svc.GetFolder("\").RegisterTaskDefinition("minimize-to-tray-test", task, 6, "", "", 3)
        Check(svc.GetFolder("\").GetTask("minimize-to-tray-test").Definition.Triggers.Count == 1, "the task has no login trigger")
    } finally {
        try svc.GetFolder("\").DeleteTask("minimize-to-tray-test", 0)
    }
}
Test_UnreadableDateDoesNotStopTheStart() {
    ; 1405 is 2026 in the Persian calendar; Windows has no dates before 1601.
    for date in ["1405-10-04T01:02:03Z", "not a date, but long enough"]
        Eq(FormatHiddenAtLocalShort(date), "", "time shown for " date)
    Check(RegExMatch(FormatHiddenAtLocalShort("2026-12-25T01:02:03Z"), "^\d\d:\d\d$"), "no time shown for a good date")
    w := Victim("plain", 100, 100, "mtt odd date")
    HideAndStash(w[1])
    for entry in HiddenState_Records()
        entry.hiddenAt := "1405-10-04T01:02:03Z"
    ShellNotifyDelete(Only().trayUid)
    Groups.Clear()
    RescueOrphanedWindows()
    Check(IsObject(rescueGui), "the rescue dialog did not open")
}
Test_TimeOfAHideIgnoresTheUsersCalendar() {
    ; The suite cannot switch the calendar of Windows. IsoUtc() works on the digits alone, so
    ; look in the source that the time is written with it.
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "entry.hiddenAt := IsoUtc(A_NowUTC)"), "the time is not written with IsoUtc()")
    Eq(IsoUtc("20261225010203"), "2026-12-25T01:02:03Z", "stamp")
    from := A_NowUTC
    HiddenState_Append(T_Record(5))
    written := HiddenState_Read()[1].hiddenAt
    stamp := RegExReplace(written, "\D")
    Check(StrLen(written) == 20 && stamp >= from && stamp <= A_NowUTC, "time of the hide: " written)
}
Test_UninstallKeepsTheListWhileAWindowStaysHidden() {
    shy := Victim("noshow", 100, 100, "mtt unshowable at uninstall")[1]
    plain := Victim("plain", 100, 100, "mtt at uninstall")[1]
    HideAndStash(shy), HideAndStash(plain)
    ShowWindowsBeforeUninstall()
    Eq(Visible(plain), 1, "the window that can be shown")
    Eq(Visible(shy), 0, "test setup: the other window")
    Check(SavedHwnds().Has(shy), "a window that is still hidden lost its record")
    HiddenState_Remove(shy)
    ShowWindowsBeforeUninstall()
    Check(!DirExist(APP_DATA_DIR), "the folder is still there after every window was shown")
}
T_LoginTask(path) {
    ; As CreateOrUpdateScheduledTask() writes it, but it never starts: it has no trigger.
    svc := ComObject("Schedule.Service")
    svc.Connect()
    task := svc.NewTask(0)
    action := task.Actions.Create(0)
    action.Path := A_WinDir "\System32\cmd.exe"
    action.Arguments := '/c start "" "' path '"'
    svc.GetFolder("\").RegisterTaskDefinition(SCHED_TASK_NAME, task, 6, "", "", 3)
}
T_Record(hwnd) => { hwnd: hwnd, pid: 6, procName: "a.exe", procPath: "C:\a.exe", appPath: "C:\a.exe", title: "t" }
T_ForgetRecords() {
    ; As in a new start.
    global hiddenRecords := [], hiddenRecordsLoaded := false
}
Test_HotkeysWaitForTheStartToFinish() {
    ; start.ahk writes A_IsSuspended when it exits. An install step exits early.
    out := T_SANDBOX "\suspended.txt"
    EnvSet("LOCALAPPDATA", T_SANDBOX "\start")
    EnvSet("MTT_TEST_OUT", out)
    for args, expected in Map("--veloapp-obsoleted 1.0.0", "1", "", "0") {
        try FileDelete(out)
        RunWait(Format('"{1}" /ErrorStdOut "{2}\start.ahk" {3}', A_AhkPath, A_ScriptDir, args))
        Eq(FileExist(out) ? FileRead(out) : "nothing", expected, "A_IsSuspended at the exit of a start with '" args "'")
    }
    EnvSet("LOCALAPPDATA", T_SANDBOX)
}
Test_RestoreDuringHideDoesNotLoseTheWindow() {
    ; A click on the tray icon after the window got its entry but before it is hidden. Writing
    ; the record walks the list of records in between, so that is where the click comes.
    global hiddenRecords
    w := Victim("plain", 100, 100, "mtt restored too early")
    seen := ""
    hiddenRecords := T_WatchedRecords()
    hiddenRecords.onWalk := ClickEarly
    HideAndStash(w[1])
    Eq(seen, "visible, in the tray", "test setup: the window at the click")
    Check(Visible(w[1]) || HwndToGroup(w[1]) != "", "the window is hidden and has no tray entry")

    ClickEarly() {
        name := HwndToGroup(w[1])
        seen := (Visible(w[1]) ? "visible" : "hidden") ", " (name != "" ? "in the tray" : "not in the tray")
        if (name != "")
            RestoreWindow(name, w[1])
    }
}
class T_WatchedRecords extends Array {
    ; Calls onWalk once, when the list is walked for the first time.
    onWalk := ""
    __Enum(n) {
        action := this.onWalk
        this.onWalk := ""
        if (action)
            action()
        return super.__Enum(n)
    }
}
Test_ExitWritesTheStateFileOnce() {
    ; Each failed write takes 200 ms, so one write per window would show.
    global HIDDEN_STATE_FILE, RESCUE_LOG_FILE
    w := Victim("plain", 100, 100, "mtt exit 1", "mtt exit 2", "mtt exit 3")
    for hwnd in w
        HideAndStash(hwnd)
    stateFile := HIDDEN_STATE_FILE, logFile := RESCUE_LOG_FILE
    HIDDEN_STATE_FILE := T_SANDBOX "\no such folder\hidden.json"
    RESCUE_LOG_FILE := T_SANDBOX "\exit-writes.log"
    T_Exit()
    HIDDEN_STATE_FILE := stateFile, RESCUE_LOG_FILE := logFile
    writes := 0
    Loop Read T_SANDBOX "\exit-writes.log"
        writes += InStr(A_LoopReadLine, "no such folder") ? 1 : 0
    Eq(writes, 1, "failed writes logged during the exit")
    for i, hwnd in w
        Eq(Visible(hwnd), 1, "window " i " visible after exit")
}
Test_MissingGroupIconIsAddedAgain() {
    w := Victim("plain", 100, 100, "mtt icon lost")
    HideAndStash(w[1])
    uid := Only().trayUid
    Check(DiagProbeIconExists(scriptGuiHwnd, uid), "test setup: icon present")
    ShellNotifyDelete(uid)
    Check(!DiagProbeIconExists(scriptGuiHwnd, uid), "test setup: icon gone")
    wasCritical := A_IsCritical
    DiagHeartbeat()     ; made for a thread of its own: it leaves Critical on
    Critical(wasCritical)
    Check(DiagProbeIconExists(scriptGuiHwnd, uid), "icon still missing after a heartbeat")
}
Test_IconThatAppearsLateIsUsed() {
    ; A busy Explorer reports a failure and adds the icon all the same. Here it is there from the
    ; start, so every try to add it fails.
    w := Victim("plain", 100, 100, "mtt late icon")
    uid := nextTrayUid, said := ""
    Check(ShellNotifyAdd(uid, DllCall("LoadIconW", "Ptr", 0, "Ptr", 32512, "Ptr"), "mtt late icon"), "test setup: icon not added")
    Check(!ShellNotifyAdd(uid, DllCall("LoadIconW", "Ptr", 0, "Ptr", 32512, "Ptr"), "mtt late icon"), "test setup: the same icon was added twice")
    SetTimer(CloseMessage, 50)
    try {
        HideAndStash(w[1])
        Eq(said, "", "message shown")
        Eq(Visible(w[1]), 0, "visible after hide")
        Eq(Groups.Count, 1, "tray groups")
        ClickTray(WM_LBUTTONUP)
        Eq(Visible(w[1]), 1, "visible after a click on the icon")
        Eq(Groups.Count, 0, "tray groups left")
    } finally {
        SetTimer(CloseMessage, 0)
        ShellNotifyDelete(uid)
    }

    CloseMessage() {
        if (box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())) {
            said := WinGetText(box)
            WinClose(box)
        }
    }
}
Test_DiagLogIsCapped() {
    line := Format("{:1000}", "x") "`n", big := ""
    Loop 1100
        big .= line
    try FileDelete(DIAG_LOG_FILE)
    FileAppend(big, DIAG_LOG_FILE, "UTF-8")
    DiagLog("after the cap")
    Check(FileGetSize(DIAG_LOG_FILE) < 1000, "log not rotated: " FileGetSize(DIAG_LOG_FILE) " bytes")
    Check(FileExist(StrReplace(DIAG_LOG_FILE, ".log", ".prev.log")), "previous log not kept")
}
Test_DiagLogIsCappedInAnyFolder() {
    ; The profile folder of a user named j.logan has ".log" in its name too.
    global DIAG_LOG_FILE
    logFile := DIAG_LOG_FILE, folder := T_SANDBOX "\j.logan"
    DirCreate(folder)
    DIAG_LOG_FILE := folder "\tray-diag.log"
    try {
        FileAppend(T_Repeat(Format("{:1000}", "x") "`n", 1100), DIAG_LOG_FILE, "UTF-8")
        DiagLog("after the cap")
        Check(FileGetSize(DIAG_LOG_FILE) < 1000, "log not rotated: " FileGetSize(DIAG_LOG_FILE) " bytes")
        Check(FileExist(folder "\tray-diag.prev.log"), "previous log not kept")
    } finally {
        DIAG_LOG_FILE := logFile
    }
}
Test_IconExtractionDoesNotLeak() {
    count := () => DllCall("GetGuiResources", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "UInt", 1, "UInt")
    DllCall("DestroyIcon", "Ptr", GetExeIcon(A_AhkPath))
    before := count()
    Check(before > 0, "test setup: no USER object count")
    Loop 60 {
        h := GetExeIcon(A_AhkPath)
        if (A_Index == 1)
            Check(h, "no icon extracted")
        DllCall("DestroyIcon", "Ptr", h)
    }
    Check(count() - before < 30, "USER objects grew by " (count() - before) " over 60 extractions")
}

Test_ReopeningAboutKeepsItsThemeControls() {
    ShowAbout()
    n := aboutControlRefs.Count
    ShowAbout()
    Check(n > 0, "test setup: no controls recorded")
    Eq(aboutControlRefs.Count, n, "controls the theme switch can reach after opening About twice")
    CloseAbout()
}
Test_AboutOpensWithADamagedImage() {
    global appImagePath
    image := appImagePath
    appImagePath := T_SANDBOX "\empty.png"
    FileAppend("", appImagePath)
    try {
        ShowAbout()
        Check(DllCall("IsWindowVisible", "Ptr", aboutGui.Hwnd), "About is not on screen")
        Check(IsObject(aboutThemePill), "About was not built to the end")
    } finally {
        appImagePath := image
        CloseAbout()
    }
}
Test_ThemeSwitchReachesEveryOpenDialog() {
    global UpdateVersion := "9.9.9"
    before := themeState
    w := Victim("plain", 100, 100, "mtt themed rescue", "mtt themed exit")
    T_Orphan([w[1]])
    HideAndStash(w[2])
    ShowUpdateDialog()
    ConfirmExitFromMenu()
    ToggleTheme()
    want := GetThemePalette(themeState).bg
    Check(themeState != before, "test setup: theme did not change")
    Eq(updateGui.BackColor, want, "update dialog background")
    Eq(exitGui.BackColor, want, "exit dialog background")
    Eq(rescueGui.BackColor, want, "rescue dialog background")
    ToggleTheme()
    CloseRescue()
    CloseUpdateDialog()
    CloseExitDialog()
}
Test_ThemePillTooltips() {
    other := (themeState = "light") ? "dark" : "light"
    Check(InStr(ThemeHalfTip(themeState), "(on)"), "active half: " ThemeHalfTip(themeState))
    Check(InStr(ThemeHalfTip(other), "Switch to " other), "inactive half: " ThemeHalfTip(other))
}
Test_DarkModeFunctionsAreFound() {
    ; Windows has them since build 17763; before that the app must not look for them.
    ; The build is read here on its own, so that a wrong WindowsBuild() cannot hide itself.
    RegExMatch(A_OSVersion, "^\d+\.\d+\.(\d+)$", &version)
    build := Integer(version[1])
    Eq(WindowsBuild(), build, "WindowsBuild() for " A_OSVersion)
    wanted := (build >= 17763)
    for ordinal, name in Map(133, "AllowDarkModeForWindow", 135, "SetPreferredAppMode", 136, "FlushMenuThemes") {
        Eq(UxthemeOrdinal(ordinal) ? 1 : 0, wanted, name " found on build " build)
        Eq(UxthemeOrdinal(ordinal, 17762), 0, name " on build 17762")
        if (wanted)     ; on an older Windows these numbers may belong to other functions
            Check(UxthemeOrdinal(ordinal, 17763), name " not found on build 17763")
    }
}
Test_DarkModeValueFitsTheWindowsBuild() {
    for build, expected in Map(17763, "1 0", 18361, "1 0", 18362, "2 3", 26100, "2 3")
        Eq(AppDarkModeValue("dark", build) " " AppDarkModeValue("light", build), expected, "dark and light on build " build)
}
Test_ExitDialogCountIsCurrent() {
    w := Victim("plain", 100, 100, "mtt count 1", "mtt count 2")
    HideAndStash(w[1])
    ConfirmExitFromMenu()
    HideAndStash(w[2])
    ConfirmExitFromMenu()
    Check(InStr(exitGui.txtCount.Text, "2 app windows"), "text: " exitGui.txtCount.Text)
    CloseExitDialog()
}
Test_HelperResultIsParsed() {
    r := ParseHelperResult("ok`n1.2.3`n### Fixed`n- a " Chr(0x2192) " b`n")
    Eq(r.status, "ok", "status")
    Eq(r.version, "1.2.3", "version")
    Eq(r.text, "### Fixed`n- a " Chr(0x2192) " b", "text")
    Eq(ParseHelperResult("none`n`n").status, "none", "status without a release")
    Eq(ParseHelperResult("").status, "error", "status of a helper that died")
}
Test_UpdateNoticeWithoutTheIconFile() {
    ; The icon with the dot lies in the temp folder, which Windows cleans while the app runs.
    global UpdateAvailable, appUpdateIconPath
    icon := appUpdateIconPath
    appUpdateIconPath := T_SANDBOX "\no-such-icon.ico"
    UpdateAvailable := true
    try {
        SetTrayIconForUpdateState()
        Check(InStr(A_IconTip, "Update available"), "tooltip: <" A_IconTip ">")
    } finally {
        appUpdateIconPath := icon
        UpdateAvailable := false
        SetTrayIconForUpdateState()
    }
}
Test_UpdateResultOnlyActsWhenAsked() {
    ; "ok" with Update now not pressed must not restart the app. Here no helper lies beside the
    ; tests, so a wrong restart shows a message box and the run stops making progress.
    global UpdateVersion := "9.9.9"
    done := { status: "ok", version: "9.9.9", text: "" }
    OnUpdateDownloaded(done)
    ShowUpdateDialog()
    OnUpdateDownloaded(done)
    Check(IsObject(updateGui), "the reopened dialog was closed")
    CloseUpdateDialog()
}
Test_UpdateHelperThatCannotStartKeepsTheApp() {
    ; No updater-helper.exe lies beside the tests.
    global UpdateVersion := "9.9.9"
    said := ""
    ShowUpdateDialog()
    updateGui.installWanted := true
    updateGui.btnUpdate.Enabled := false
    SetTimer(AnswerMessage, 50)
    try {
        OnUpdateDownloaded({ status: "ok", version: "9.9.9", text: "" })
        Check(InStr(said, "could not be installed"), "message: <" said ">")
        Eq(updateGui.btnUpdate.Enabled, 1, "Update now can be pressed")
    } finally {
        SetTimer(AnswerMessage, 0)
        CloseUpdateDialog()
    }

    AnswerMessage() {
        if (box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())) {
            SetTimer(AnswerMessage, 0)
            said := WinGetText(box)
            WinClose(box)
        }
    }
}
T_StandInHelper(code) {
    ; A copy of AutoHotkey in the place of updater-helper.exe. The first word it is started with is
    ; the command, "check", and AutoHotkey takes that for the script file to run.
    FileCopy(A_AhkPath, A_ScriptDir "\updater-helper.exe", true)
    try FileDelete(A_ScriptDir "\check")
    FileAppend("#SingleInstance Off`n#NoTrayIcon`n" code "`n", A_ScriptDir "\check", "UTF-8")
}
T_RemoveHelper() {
    ; Windows can hold a program file for a moment after the program has ended.
    for name in ["updater-helper.exe", "check"]
        T_Wait(Removed.Bind(A_ScriptDir "\" name), "cannot remove from the tests folder: " name)

    Removed(file) {
        try FileDelete(file)
        return !FileExist(file)
    }
}
Test_AnswerOfTheUpdateHelperIsTaken() {
    answer := ""
    T_StandInHelper('FileAppend("ok``n1.2.3``nnotes", A_Args[1], "UTF-8-RAW")')
    try {
        Check(RunUpdateHelper("check", "", Answered), "the helper was not started")
        T_Wait(() => IsObject(answer), "the end of the helper was not noticed")
        Eq(answer.status " " answer.version " " answer.text, "ok 1.2.3 notes", "answer")
        left := 0
        Loop Files APP_DATA_DIR "\update-*"
            left++
        Eq(left, 0, "answer files left")
    } finally {
        T_RemoveHelper()
    }

    Answered(result) {
        answer := result
    }
}
Test_AnswerForAnotherCopyIsLeftAlone() {
    ; Two copies of the app, in two folders, use the same data folder. Our helper ends without an
    ; answer, and the answer for the other copy arrives meanwhile.
    theirs := APP_DATA_DIR "\update-check.txt", answer := ""
    T_StandInHelper("ExitApp")
    wasCritical := Critical("On")       ; the app looks for its answer in a timer: not before theirs is there
    try {
        Check(RunUpdateHelper("check", "", Answered), "the helper was not started")
        FileAppend("ok`n9.9.9`nnotes", theirs, "UTF-8-RAW")
        Critical(wasCritical)
        T_Wait(() => IsObject(answer), "the end of the helper was not noticed")
        Eq(answer.status, "error", "status")
        Check(FileExist(theirs), "the other copy's answer was deleted")
    } finally {
        Critical(wasCritical)
        try FileDelete(theirs)
        T_RemoveHelper()
    }

    Answered(result) {
        answer := result
    }
}
Test_OldAnswerFilesAreDeleted() {
    old := APP_DATA_DIR "\update-check-1.txt", fresh := APP_DATA_DIR "\update-check-2.txt", other := APP_DATA_DIR "\old-notes.txt"
    try {
        for file in [old, fresh, other]
            FileAppend("ok`n9.9.9`nnotes", file, "UTF-8-RAW")
        for file in [old, other]
            FileSetTime(DateAdd(A_Now, -2, "Days"), file)
        DeleteOldAnswerFiles()
        Check(!FileExist(old), "an answer of two days ago is still there")
        Check(FileExist(fresh), "an answer of today was deleted")
        Check(FileExist(other), "a file that is no answer was deleted")
    } finally {
        for file in [old, fresh, other]
            try FileDelete(file)
    }
}
Test_FailedUpdateCheckIsLogged() {
    said := T_DiagLog(() => OnUpdateChecked({ status: "error", version: "", text: "No such host`r`nis known." }))
    Check(InStr(said, "UPDATE-CHECK failed: No such host is known."), "log: <" said ">")
    Eq(StrSplit(Trim(said, "`n"), "`n").Length, 1, "lines")
    said := T_DiagLog(() => OnUpdateChecked({ status: "error", version: "", text: "" }))
    Check(InStr(said, "UPDATE-CHECK failed: no answer from the helper"), "log without a message: <" said ">")
    Eq(T_DiagLog(() => OnUpdateChecked({ status: "none", version: "", text: "" })), "", "log when there is no newer version")
}
Test_UpdateThatCouldNotBeInstalledIsReported() {
    ; updater-helper.exe then starts the app with /updatefailed. The notification cannot be seen
    ; from here; a line in the log goes with it.
    logFile := T_SANDBOX "\start\bilbospocketses\minimize-to-tray\tray-diag.log"
    EnvSet("LOCALAPPDATA", T_SANDBOX "\start")
    EnvSet("MTT_TEST_OUT", T_SANDBOX "\suspended.txt")
    try {
        for args, expected in Map("", 0, "/updatefailed", 1) {
            try FileDelete(logFile)
            RunWait(Format('"{1}" /ErrorStdOut "{2}\start.ahk" {3}', A_AhkPath, A_ScriptDir, args))
            said := FileExist(logFile) ? FileRead(logFile, "UTF-8") : ""
            Check(InStr(said, "==== DiagInit ===="), "test setup: no log of a start with '" args "'")
            Eq(InStr(said, "UPDATE failed: ") ? 1 : 0, expected, "failure reported by a start with '" args "'")
        }
    } finally {
        EnvSet("LOCALAPPDATA", T_SANDBOX)
    }
}
