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
global T_Checks := 0, T_Problems := [], T_Pids := [], T_KeysDown := [], T_HoldTimer := 0, T_MarkKey := ""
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
        Test_MiddleClickOnADocumentWindowIsThePrograms,
        Test_MiddleClickHidesTheWindowItWasOn,
        Test_MiddleClickWorksAfterTheAppWasBusy,
        Test_HoldingTheHotkeyHidesOneWindow,
        Test_HiddenWindowIsNotInFrontAnyMore,
        Test_WindowRightBehindGetsTheFront,
        Test_PopupIsNotTheNextWindow,
        Test_LockedWindowIsNotTheNextWindow,
        Test_WindowAboveGetsTheFrontWhenNoneIsBehind,
        Test_SlowDesktopIsNotAFrozenOne,
        Test_WindowComesBackInFrontOfAFrozenOne,
        Test_HoldingTheDiagnosticKeysWritesOnce,
        Test_ShiftEscIsLeftToOtherPrograms,
        Test_HideAndRestoreRoundTrip,
        Test_SecondHideOfSameWindowIsNotCountedTwice,
        Test_ReshownWindowCanBeHiddenAgain,
        Test_ShellAndOwnWindowsAreNeverHidden,
        Test_WindowForTrayMessagesIsThereAndHidden,
        Test_WindowThatRefusesToHideGetsNoTrayEntry,
        Test_WindowThatCannotBeShownStaysInTray,
        Test_FrozenProgramDoesNotFreezeTheRestore,
        Test_FrozenProgramIsNotHidden,
        Test_StandInForAFrozenWindowMeansThatWindow,
        Test_ProgramsOwnWindowOfClassGhostIsHidden,
        Test_QuestionToAFrozenProgramEndsWhileWindowsClose,
        Test_QuestionForTheTitleBarEndsWhileWindowsClose,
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
        Test_LoginTaskOfAGoneCopyIsTold,
        Test_RefusalSaysWhatToDo,
        Test_RefusedOffInAboutLeavesTheOtherSetting,
        Test_RefusedTurningOnIsTold,
        Test_LoginTaskOfAnotherAccountIsNotDead,
        Test_LoginTaskWithoutAProgramMustBeThisAccounts,
        Test_ReasonOfARefusedLoginTaskIsLogged,
        Test_FailedStartWithNormalRightsIsTold,
        Test_OnlyANoToWindowsQuestionIsSilent,
        Test_TurnedOnWithNormalRightsLeavesTheLoginTask,
        Test_SettingLeavesTheTaskOfAnotherAccount,
        Test_FailedRestartAsAdministratorLeavesTheLoginTask,
        Test_TurnedOnTakesOverTheTaskOfAnotherCopy,
        Test_OnlyAClickPassesTheWordForTheLoginTask,
        Test_InstallingLeavesTheTaskOfAnotherAccount,
        Test_OldRunValueLeavesTheTaskOfAnotherAccount,
        Test_LoginTaskNamesTheAccountOfTheUser,
        Test_UnreadableDateDoesNotStopTheStart,
        Test_TimeOfAHideIgnoresTheUsersCalendar,
        Test_TimesInTheLogsIgnoreTheUsersCalendar,
        Test_LogDoesNotNameTheAccount,
        Test_RescueLogDoesNotNameTheAccount,
        Test_LineBreakBehindTheFolderHidesTheNameToo,
        Test_TimeOfTheDiagnosticIgnoresTheUsersCalendar,
        Test_UninstallKeepsTheListWhileAWindowStaysHidden,
        Test_HotkeysWaitForTheStartToFinish,
        Test_StartOffersAWindowThatWasLeftHidden,
        Test_GlobalsHaveTheirFirstValueBeforeTheStart,
        Test_RestoreDuringHideDoesNotLoseTheWindow,
        Test_ExitWritesTheStateFileOnce,
        Test_MissingGroupIconIsAddedAgain,
        Test_IconThatAppearsLateIsUsed,
        Test_IconThatAppearsDuringTheWaitIsUsed,
        Test_DiagLogIsCapped,
        Test_DiagLogIsCappedInAnyFolder,
        Test_IconExtractionDoesNotLeak,
        Test_ReopeningAboutKeepsItsThemeControls,
        Test_AboutOpensWithADamagedImage,
        Test_AboutLabelsCanBeReadInBothThemes,
        Test_ThemeSwitchReachesEveryOpenDialog,
        Test_DialogsAnswerWhileTheyAreBuilt,
        Test_ThemePillTooltips,
        Test_DarkModeFunctionsAreFound,
        Test_DarkModeValueFitsTheWindowsBuild,
        Test_ExitDialogCountIsCurrent,
        Test_HelperResultIsParsed,
        Test_UpdateNoticeWithoutTheIconFile,
        Test_UpdateResultOnlyActsWhenAsked,
        Test_UpdateHelperThatCannotStartKeepsTheApp,
        Test_FailedDownloadIsLogged,
        Test_HelperThatDoesNotStartIsLogged,
        Test_InstallingGetsAnAnswerFile,
        Test_AnswerOfTheUpdateHelperIsTaken,
        Test_AnswerForAnotherCopyIsLeftAlone,
        Test_OldAnswerFilesAreDeleted,
        Test_FailedUpdateCheckIsLogged,
        Test_UpdateThatCouldNotBeInstalledIsReported,
        Test_RuntimeOfTheHelperIsReadByWindowsPowerShell,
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
    global T_Pids, T_MarkKey
    T_StopHolding()
    if (T_MarkKey != "")
        try Hotkey(T_MarkKey, "Off")    ; it is not there when making it failed
    T_MarkKey := ""
    while (T_KeysDown.Length)
        T_KeyUp(T_KeysDown[T_KeysDown.Length])
    try CloseRescue()
    for pid in T_Pids {
        try ProcessClose(pid)
        if (ProcessWaitClose(pid, 60))
            T_Problems.Push("test setup: process " pid " still runs a minute after it was killed")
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
    started := A_TickCount
    Loop {
        if (A_TickCount - started > 60000)
            throw Error("test setup: no windows of the victim '" mode "' after a minute")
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
    ; Wait for something that comes by itself. Gives up after a minute, so that the run goes on, and
    ; returns whether it came. A hotkey or a timer that runs on top of the test holds this loop up;
    ; that time counts for 2.5 s at most, so a slow but right run is not cut short.
    spent := 0, came := false
    while (spent < 60000) {
        turn := A_TickCount
        if (condition()) {
            came := true
            break
        }
        Sleep(20)
        spent += Min(A_TickCount - turn, 2500)
    }
    Check(came, what)
    return came
}
T_RunToEnd(cmd, options := "") {
    Run(cmd, , options, &pid)
    T_Pids.Push(pid)        ; closed by T_Teardown() if it is still there
    if (T_Wait(() => !ProcessExist(pid), "test setup: still running after a minute: " cmd))
        T_Pids.Pop()
}
T_InFront(hwnd) {
    ; Whether the window is in front; asks for it when it is not. Windows' Search panel does not
    ; make room for it, but closes on Esc. Never while a test holds keys: Esc with those is another key.
    static asked := 0, since := 0
    if (!WinActive(hwnd))
        WinActivate(hwnd)
    if (WinActive(hwnd)) {
        asked := 0
        return true
    }
    if (asked != hwnd) {
        asked := hwnd, since := A_TickCount
    } else if (A_TickCount - since > 1000 && !T_KeysDown.Length) {
        T_KeyDown(VK_ESCAPE), T_KeyUp(VK_ESCAPE)
        since := A_TickCount
    }
    return false
}
T_CouldBeNext(hwnd) {
    ; Whether the app could take this one for the next window after a hide: it passes over what is not
    ; on the screen or minimized, and popups, tool windows, disabled windows and windows that do not want the front.
    ; 0x08000080 is WS_EX_NOACTIVATE and WS_EX_TOOLWINDOW.
    cloaked := 0, cls := "", style := 0x80
    DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14, "UInt*", &cloaked, "UInt", 4)
    try cls := WinGetClass(hwnd), style := WinGetExStyle(hwnd)
    return !cloaked && !(style & 0x08000080)
        && cls != "Xaml_WindowedPopupClass" && !DllCall("IsIconic", "Ptr", hwnd) && HideRequestRefusal(hwnd) == ""
        && DllCall("IsWindowEnabled", "Ptr", hwnd)
}
T_RightBehind(hwnd, wanted*) {
    ; Whether the wanted windows come right behind this one, in their order. What the app passes over
    ; may lie in between: there are always hidden windows, and a popup of Explorer's can come at any moment.
    at := 0
    for other in WinGetList() {
        if (other = hwnd) {
            at := 1
        } else if (at && other = wanted[at]) {
            if (++at > wanted.Length)
                return true
        } else if (at && T_CouldBeNext(other)) {
            return false
        }
    }
    return false
}
T_OthersOnTheScreen(stay*) {
    ; Every window that the app could take for the next one, but for these.
    list := []
    for hwnd in WinGetList() {
        isOurs := false
        for one in stay
            isOurs := isOurs || one = hwnd
        if (!isOurs && T_CouldBeNext(hwnd))
            list.Push(hwnd)
    }
    return list
}
T_HideTheOthers(away, stay*) {
    ; Hides them, and puts them into away for T_ShowAgain(), which the row calls in its finally.
    for hwnd in T_OthersOnTheScreen(stay*) {
        away.Push(hwnd)
        try WinHide(hwnd)
    }
}
T_ShowAgain(away) {
    for hwnd in away
        try WinShow(hwnd)       ; it throws for a window that was closed meanwhile
}
T_FrontAfterAHide(wanted) {
    ; What is in front, once it is the wanted window or after a second.
    since := A_TickCount
    while (DllCall("GetForegroundWindow", "Ptr") != wanted && A_TickCount - since < 1000)
        Sleep(20)
    return DllCall("GetForegroundWindow", "Ptr")
}
T_PointAt(x, y, hwnd, onChild := false) {
    ; Put the cursor there, and make sure that it is over that window and over a child of it or not.
    ; Returns the child.
    WinActivate(hwnd)
    DllCall("SetCursorPos", "Int", x, "Int", y)
    Sleep(50)
    MouseGetPos(, , &under, &child, 3)
    Eq(under, hwnd, "test setup: window under the cursor")
    Eq(child ? 1 : 0, onChild ? 1 : 0, "test setup: a child window under the cursor")
    return child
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
    global T_MarkKey := modifiers "F24"
    Hotkey(T_MarkKey, Arrived, "On")
    T_KeyDown(VK_F24)
    T_KeyUp(VK_F24)

    Arrived(name) {
        Hotkey(name, "Off")
        T_MarkKey := ""
        action()
    }
}
T_KeysAreSeen(hwnd) {
    ; What every test with keys rests on, shown without the app: the window comes to the front,
    ; KeyWait, which the app uses, sees a sent key go down and up, and a sent key arrives as a
    ; hotkey. When this is false the test has failed already, and says nothing about the app.
    if (!T_Wait(() => T_InFront(hwnd), "test setup: the test's window does not come to the front, so its keys would go elsewhere"))
        return false
    T_KeyDown(VK_Z)
    down := T_Wait(() => !KeyWait("z", "T0.01"), "test setup: KeyWait does not see that a sent key is down")
    T_KeyUp(VK_Z)
    up := T_Wait(() => KeyWait("z", "T0.01"), "test setup: KeyWait does not see that a sent key came up")
    arrived := false
    T_AfterTheKeys("", () => arrived := true)
    return T_Wait(() => arrived, "test setup: a sent key does not arrive as a hotkey") && down && up
}
T_HoldZ(modifiers, next, atEnd) {
    ; Hold Z down, with the modifiers that are down already: a timer sends it every 40 ms without
    ; letting go, while next() says "press". On "wait" it does not, on "done" it is over. Then
    ; atEnd() looks at the result, with Z still down, and Z comes up.
    ;
    ; The test itself cannot end this: it stands still while the app's hotkey waits for Z to come
    ; up. So the timer has the limits: 30 s for the presses and 15 s for the key that marks their
    ; end. Both are over before T_Wait() gives up, which happens only when no timer runs at all.
    global T_HoldTimer := Tick
    started := A_TickCount, marked := 0, over := false, lost := false
    SetTimer(Tick, 40)
    T_Wait(() => over, "test setup: the timer that holds the key does not run")
    Check(!lost, "test setup: the key that marks the end of the presses did not arrive")
    return over && !lost

    Tick() {
        if (marked) {
            if (A_TickCount - marked > 15000) {
                lost := true
                LetGo()
            }
            return
        }
        what := (A_TickCount - started > 30000) ? "done" : next()
        if (what = "press") {
            T_KeyDown(VK_Z)
        } else if (what = "done") {
            marked := A_TickCount
            T_AfterTheKeys(modifiers, LetGo)
        }
    }
    LetGo() {
        if (over)
            return
        T_StopHolding()
        try {
            atEnd()
        } finally {
            T_KeyUp(VK_Z)
            over := true
        }
    }
}
T_StopHolding() {
    global T_HoldTimer
    if (T_HoldTimer)
        SetTimer(T_HoldTimer, 0)
    T_HoldTimer := 0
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
    T_Wait(() => T_InFront(other), "test setup: the other window does not come to the front")
    WinGetPos(&x, &y, &w, &h, target)
    DllCall("SetCursorPos", "Int", x + w // 2, "Int", y + 12)
    Sleep(50)
    MouseGetPos(, , &under)
    Eq(under, target, "test setup: window under the cursor")
    Check(MouseOverTitleBar(), "cursor on the title bar of an inactive window is not recognized")
    T_Wait(() => T_InFront(target), "test setup: the window does not come to the front")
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
    ; says: what the windows answer, from the one under the cursor up to the top one (2 = title bar,
    ; 4294967295 = the "transparent" of a 32-bit program). If Windows names another window there,
    ; the row fails with "test setup" and says nothing about the app.
    ; frame32 alone also passes when that "transparent" is not understood, because the top window
    ; says yes; nested does not, because there the top window says no.
    for kind, row in Map("frame", { says: "1 2", what: "a child that says no over a top window that says yes (Settings)" }
                       , "frame32", { says: "4294967295 2", what: "a child of a 32-bit program that says transparent over a top window that says yes" }
                       , "scaffold", { says: "2 1", what: "a child that says yes over a top window that says no (File Explorer)" }
                       , "nested", { says: "4294967295 2 1", what: "a transparent child of a 32-bit program over a child that says yes" }) {
        w := Victim(kind, 60 + A_Index * 60, 60 + A_Index * 60, "mtt " kind)[1]
        WinGetClientPos(&x, &y, &width, &height, w)
        child := T_PointAt(x + width * 3 // 4, y + height // 2, w, true)
        Eq(T_HitAnswers(child, w), row.says, "test setup: answers of the windows under the cursor, " kind)
        Check(MouseOverTitleBar(), "not recognized: " row.what)
    }
}
T_HitAnswers(hwnd, top) {
    said := ""
    while (hwnd) {
        said .= (said = "" ? "" : " ") . (SendMessage(WM_NCHITTEST, 0, 0, , hwnd) & 0xFFFFFFFF)
        if (hwnd == top)
            break
        hwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 1, "Ptr")   ; GA_PARENT
    }
    return said
}
Test_MiddleClickOnADocumentWindowIsThePrograms() {
    ; Some programs keep several documents in one window, each in a window of its own with a title
    ; bar (MDI). Hiding the whole program for a click there would be wrong.
    plain := Victim("plain", 40, 420, "mtt clicked first")[1]
    w := Victim("document", 420, 160, "mtt documents")[1]
    clickOnce := '"' A_AhkPath '" "' T_VICTIM '" click 1 0'
    T_PointAtTitle(plain)
    T_RunToEnd(clickOnce)
    if (!T_Wait(() => !Visible(plain), "test setup: a middle-click on a title bar does nothing, so one that reaches the program proves nothing"))
        return
    WinGetClientPos(&x, &y, &width, &height, w)
    child := T_PointAt(x + width * 3 // 4, y + height // 2, w, true)
    Eq(T_HitAnswers(child, w), "2 1", "test setup: answers of the windows under the cursor")
    Eq(DllCall("GetWindowLongW", "Ptr", child, "Int", -16, "UInt") & 0xC00000, 0xC00000, "test setup: title bar in the style of the document window")
    Check(!MouseOverTitleBar(), "the title bar of a document window counts as the program's")
    T_RunToEnd(clickOnce)
    T_Wait(() => !Visible(w) || Clicks("up"), "the middle-click neither reached the program nor hid it")
    Eq(Visible(w), 1, "the program's window is visible")
    Eq(Clicks("down") " " Clicks("up"), "1 1", "middle button down and up that reached the program")
    Eq(HwndToGroup(w), "", "tray entry of the program")

    Clicks(what) => DllCall("GetPropW", "Ptr", w, "Str", "mtt-test-" what, "Ptr")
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
    ; Windows drops a mouse hook that answers too late (300 ms) more than ten times. Nobody answers
    ; while this thread is blocked, as in a slow file or shell call: it is, until the other process
    ; has clicked 12 times and is gone. AutoHotkey then answers by itself after #HotIfTimeout.
    ;
    ; A red row here is the app's when the clicks took about 300 ms each: Windows gave up on every
    ; one. When some took much longer, or the waits of 200 ms did, the computer stood still for a
    ; time and the answers came too late for that reason; the message then begins with "test setup".
    first := Victim("plain", 420, 420, "mtt clicked while idle")[1]
    busy  := Victim("plain", 420, 160, "mtt clicked while busy")[1]
    after := Victim("plain", 40, 420, "mtt clicked after that")[1]
    clicks := '"' A_AhkPath '" "' T_VICTIM '" click '
    report := T_SANDBOX "\clicks.txt"
    limit := RegRead("HKEY_CURRENT_USER\Control Panel\Desktop", "LowLevelHooksTimeout", 300)
    Check(limit >= 300, "test setup: Windows is set to wait only " limit " ms for the answer to a click")
    T_PointAtTitle(first)
    T_RunToEnd(clicks "1 0")
    if (!T_Wait(() => !Visible(first), "test setup: a middle-click does nothing before the app is busy either"))
        return

    T_PointAtTitle(busy)
    go := DllCall("CreateEventW", "Ptr", 0, "Int", 1, "Int", 0, "Str", "mtt-test-click", "Ptr")
    Run(clicks '12 1 "' report '"', , , &pid)
    T_Pids.Push(pid)
    clicker := DllCall("OpenProcess", "UInt", 0x00100000, "Int", 0, "UInt", pid, "Ptr")    ; SYNCHRONIZE
    try {
        Check(clicker, "test setup: no handle of the clicking process, so this thread would not wait for it")
        if (!clicker || !T_Wait(() => FileExist(report), "test setup: the clicking process does not get ready"))
            return
        DllCall("SetEvent", "Ptr", go)
        ended := DllCall("WaitForSingleObject", "Ptr", clicker, "UInt", 60000, "UInt")
        Eq(ended, 0, "test setup: this thread was blocked until the clicking process had ended (0 = yes)")
        lines := StrSplit(Trim(FileRead(report), "`n"), "`n")
        if (ended || lines.Length != 3) {
            Eq(lines.Length, 3, "test setup: lines in the report of the clicking process")
            return
        }
        T_Pids.Pop()
        ; Nobody answered the first click, so it was held up: 200 ms by AutoHotkey, or 300 by Windows.
        held := Integer(StrSplit(lines[2], " ")[1])
        Check(held >= 150, "test setup: the first click took only " held " ms, so the app was not busy for it and this row proves nothing")
        stalls := 0
        for ms in StrSplit(lines[1] " " lines[3], " ")
            stalls += (ms >= 300) ? 1 : 0
        T_PointAtTitle(after)
        T_RunToEnd(clicks "1 0")
        T_Wait(() => !Visible(after), (stalls ? "test setup: this computer stands still at times, so the answers can come too late: " : "")
            . "a middle-click on a title bar does nothing after the app was busy. The 12 clicks took " lines[2]
            . " ms, waits of 200 ms before and after them " lines[1] " and " lines[3] " ms")
    } finally {
        DllCall("CloseHandle", "Ptr", go)
        if (clicker)
            DllCall("CloseHandle", "Ptr", clicker)
        Suspend(true), Suspend(false)       ; sets the hook again if it is gone
    }
}
Test_HoldingTheHotkeyHidesOneWindow() {
    ; After T_KeysAreSeen() a red row is the app's, unless its message begins with "test setup".
    w := Victim("plain", 100, 100, "mtt held 1", "mtt held 2", "mtt held 3", "mtt held 4")
    if (!T_KeysAreSeen(w[1]))
        return
    presses := 0, whileHeld := 0, handled := false
    T_KeyDown(VK_LWIN), T_KeyDown(VK_SHIFT)
    if (!T_HoldZ("#+", MorePresses, () => whileHeld := Hidden()))
        return
    Check(presses >= 10 || whileHeld != 1, "test setup: only " presses " of 10 presses in 30 seconds")
    Eq(whileHeld, 1, "windows hidden by one press, held down")

    if (!T_Wait(OursInFront, "test setup: no window of the test comes to the front"))
        return
    T_KeyDown(VK_Z), T_KeyUp(VK_Z)
    T_AfterTheKeys("#+", () => handled := true)
    T_Wait(() => handled, "test setup: the key after the second press did not arrive")
    Eq(Hidden(), 2, "windows hidden after a second press")

    MorePresses() {
        if (Hidden() > 1 || presses >= 10)
            return "done"
        if (!OursInFront() || (presses && Hidden() != 1))       ; the first press has not hidden its window yet
            return "wait"
        presses++
        return "press"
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
            if (Visible(hwnd))
                return T_InFront(hwnd)
        }
        return false
    }
}
Test_HiddenWindowIsNotInFrontAnyMore() {
    ; Windows leaves a hidden window in front, and the keyboard with it. The next window has to get
    ; both, and when there is none, no hidden window may keep them.
    w := Victim("plain", 100, 100, "mtt last window", "mtt next window")
    last := w[1], next := w[2]
    if (!T_KeysAreSeen(next))
        return
    ; Everything else on the screen, such as the console this runs in, is away meanwhile.
    away := []
    try {
        for hwnd in OnTheScreen()
            away.Push(hwnd), WinHide(hwnd)
        Eq(OnTheScreen().Length, 0, "test setup: other windows on the screen")
        if (HiddenByTheHotkey(last)) {
            Eq(DllCall("GetForegroundWindow", "Ptr"), next, "in front after the hide, with a second window open")
            if (HiddenByTheHotkey(next)) {
                front := DllCall("GetForegroundWindow", "Ptr")
                Check(front != next && front != last, "a hidden window is still in front after the last hide")
            }
        }
    } finally {
        for hwnd in away
            try WinShow(hwnd)       ; it throws for a window that was closed meanwhile
    }

    HiddenByTheHotkey(hwnd) {
        handled := false
        if (!T_Wait(() => T_InFront(hwnd), "test setup: the window does not come to the front"))
            return false
        T_KeyDown(VK_LWIN), T_KeyDown(VK_SHIFT)
        T_KeyDown(VK_Z), T_KeyUp(VK_Z)
        T_AfterTheKeys("#+", () => handled := true)
        T_Wait(() => handled, "test setup: the key after the press did not arrive")
        T_KeyUp(VK_SHIFT), T_KeyUp(VK_LWIN)
        Eq(Visible(hwnd), 0, "test setup: visible after the hotkey")
        return handled && !Visible(hwnd)
    }
    OnTheScreen() {
        ; What the app passes over may stay: a popup of Explorer's can come at any moment.
        list := []
        for hwnd in WinGetList() {
            if (hwnd != last && hwnd != next && T_CouldBeNext(hwnd))
                list.Push(hwnd)
        }
        return list
    }
}
Test_WindowRightBehindGetsTheFront() {
    ; A window that is always on top comes before the hidden one in Windows' order, so a search from the
    ; top would find it first.
    w := Victim("plain", 100, 100, "mtt always on top", "mtt hidden in front", "mtt right behind")
    onTop := w[1], last := w[2], next := w[3]
    WinSetAlwaysOnTop(true, onTop)
    if (!T_Wait(Ready, "test setup: the windows are not in the order wanted"))
        return
    HideAndStash(last)
    Eq(Visible(last), 0, "test setup: hidden")
    since := A_TickCount
    while (DllCall("GetForegroundWindow", "Ptr") != next && A_TickCount - since < 1000)
        Sleep(20)
    front := DllCall("GetForegroundWindow", "Ptr")
    Check(front != onTop, "the window that is always on top got the front, not the one right behind the hidden one")
    Eq(front, next, "in front after the hide")
    Eq(Visible(onTop) " " Visible(next), "1 1", "test setup: the other two are visible")

    Ready() {
        ; In front the one to be hidden, above it the one that is always on top, right behind it the next one.
        return T_InFront(next) && T_InFront(last) && T_RightBehind(onTop, last, next) && WinActive(last)
    }
}
Test_PopupIsNotTheNextWindow() {
    ; A menu or a tooltip can have a window of its own: visible, and nobody can work in it. The same
    ; goes for a window that says itself that it does not want the front. Each of the two lies right
    ; behind the hidden window here, where the app looks first.
    w := Victim("plain", 100, 100, "mtt hidden with a popup open", "mtt behind a popup")
    last := w[1], next := w[2]
    popup := Victim("popup", 500, 100, "mtt popup")[1], shy := Victim("plain", 500, 350, "mtt wants no front")[1]
    WinSetExStyle("+0x08000000", shy)           ; WS_EX_NOACTIVATE
    ; 0x80 is WS_EX_TOOLWINDOW. Each of the two must have only what it is here for.
    Eq(WinGetClass(popup) " " (WinGetExStyle(popup) & 0x08000080), "Xaml_WindowedPopupClass 0", "test setup: class and style of the popup")
    Eq(WinGetExStyle(shy) & 0x08000080, 0x08000000, "test setup: style of the window that wants no front")
    WinHide(popup), WinHide(shy)
    for one in [popup, shy] {
        between := one      ; Ready() would not see the loop's own variable: a nested function never does
        how := between = popup ? "with a popup right behind the hidden window" : "with a window right behind the hidden one that wants no front"
        WinShow(between)
        if (T_Wait(Ready, "test setup: the windows are not in the order wanted, " how)) {
            HideAndStash(last)
            Eq(Visible(last), 0, "test setup: hidden")
            since := A_TickCount
            while (DllCall("GetForegroundWindow", "Ptr") != next && A_TickCount - since < 1000)
                Sleep(20)
            Eq(DllCall("GetForegroundWindow", "Ptr"), next, "in front after the hide, " how)
            Eq(Visible(between), 1, "test setup: still visible, " how)
            ClickTray(WM_LBUTTONUP)
        }
        WinHide(between)
    }

    Ready() {
        ; In front the one to be hidden, then the popup, then the next one.
        if (!T_InFront(next) || !T_InFront(last))
            return false
        DllCall("SetWindowPos", "Ptr", between, "Ptr", last, "Int", 0, "Int", 0, "Int", 0, "Int", 0
            , "UInt", 0x13)     ; SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE
        return T_RightBehind(last, between, next) && WinActive(last)
    }
}
Test_LockedWindowIsNotTheNextWindow() {
    ; A box that is always on top has locked its program's window, which lies right behind the hidden one.
    ; Nobody can work in that window: the box gets the front.
    w := Victim("plain", 100, 100, "mtt box always on top", "mtt locked by its box")
    box := w[1], locked := w[2], last := Victim("plain", 500, 100, "mtt hidden before a locked one")[1], away := []
    try {
        WinSetAlwaysOnTop(true, box)
        if (!T_Wait(Ready, "test setup: the windows are not in the order wanted, or others are there"))
            return
        HideAndStash(last)
        Eq(Visible(last), 0, "test setup: hidden")
        front := T_FrontAfterAHide(box)
        Check(front != locked, "the locked window got the front")
        Eq(front, box, "in front after the hide")
        Eq(Visible(box) " " Visible(locked) " " DllCall("IsWindowEnabled", "Ptr", locked), "1 1 0", "test setup: both are visible, and the one is still locked")
    } finally {
        try WinSetEnabled(true, locked)
        T_ShowAgain(away)
    }

    Ready() {
        ; In front the one to be hidden, above it the box, right behind it the locked one, and nothing else.
        T_HideTheOthers(away, box, last, locked)
        WinSetEnabled(true, locked)
        if (!T_InFront(locked) || !T_InFront(last))
            return false
        WinSetEnabled(false, locked)
        return T_RightBehind(box, last, locked) && WinActive(last) && !T_OthersOnTheScreen(box, last, locked).Length
    }
}
Test_WindowAboveGetsTheFrontWhenNoneIsBehind() {
    ; The search begins behind the hidden window. When it finds nothing there, it goes on from the top.
    w := Victim("plain", 100, 100, "mtt always on top and alone", "mtt hidden with none behind"), above := w[1], last := w[2], away := []
    try {
        WinSetAlwaysOnTop(true, above)
        if (!T_Wait(Ready, "test setup: the windows are not in the order wanted, or others are there"))
            return
        HideAndStash(last)
        Eq(Visible(last), 0, "test setup: hidden")
        Eq(T_FrontAfterAHide(above), above, "in front after the hide")
        Eq(Visible(above), 1, "test setup: the other one is visible")
    } finally {
        T_ShowAgain(away)
    }

    Ready() {
        T_HideTheOthers(away, above, last)
        return T_InFront(last) && T_RightBehind(above, last) && WinActive(last) && !T_OthersOnTheScreen(above, last).Length
    }
}
Test_SlowDesktopIsNotAFrozenOne() {
    ; A window that needs 0.6 s for each answer stands for the desktop. It also lies right behind the hidden
    ; one, so it is first asked as the next window, for 0.2 s, which is too short for it. As the desktop it
    ; gets 2 s. This window counts its answers: the app must have waited for the second one.
    last := Victim("plain", 100, 100, "mtt hidden before a slow desktop")[1], slow := Victim("slow", 500, 100, "mtt slow desktop")[1]
    if (!T_Wait(Ready, "test setup: the windows are not in the order wanted"))
        return
    T_Responds(last), T_Responds(slow)
    before := Answers()
    WinHide(last)
    if (!InFrontButHidden(last)) {
        Check(false, "test setup: Windows itself has given the front to another window")
        return
    }
    wrote := T_DiagLog(() => GiveFrontAway(last, slow))
    given := Answers() - before
    Check(InStr(wrote, "asked: the desktop hwnd=" slow ";"), "test setup: another window was asked, too: " wrote)
    Check(given >= 2, "the slow desktop was taken for a frozen one: " given " of 2 answers were there when the app went on")
    Eq(T_FrontAfterAHide(slow), slow, "in front after that")

    Ready() => T_InFront(slow) && T_InFront(last) && T_RightBehind(last, slow) && WinActive(last)
    Answers() => DllCall("GetPropW", "Ptr", slow, "Str", "mtt-test-answers", "Ptr")
}
Test_WindowComesBackInFrontOfAFrozenOne() {
    ; WinActivate alone does not get the front away from a program that froze a moment ago.
    w := Victim("plain", 100, 100, "mtt comes back")[1]
    inFront := Victim("hang", 500, 100, "mtt freezes in front")[1]
    T_Responds(inFront)
    if (!T_Wait(MayTakeTheFront, "test setup: Windows does not let this process bring a window to the front")
      || !T_Wait(() => T_InFront(inFront), "test setup: the window that will freeze does not come to the front"))
        return
    HideAndStash(w)
    Eq(Visible(w), 0, "test setup: hidden")
    T_Freeze(inFront)
    ready := JustFrozen() && DllCall("GetForegroundWindow", "Ptr") == inFront
    Check(ready, "test setup: the frozen window is not in front, or Windows counts it as frozen already")
    if (!ready)
        return
    since := A_TickCount
    ClickTray(WM_LBUTTONUP)
    clicked := A_TickCount
    while (DllCall("GetForegroundWindow", "Ptr") != w && A_TickCount - clicked < 1000)
        Sleep(20)
    result := DllCall("GetForegroundWindow", "Ptr")
    ; The result says nothing once the program is awake again, or once Windows counts it as frozen.
    asleep := T_FrozenState(inFront) == 1, counted := DllCall("IsHungAppWindow", "Ptr", inFront)
    Check(asleep, "test setup: the program was awake again before the result was there")
    Check(!asleep || !counted, "the app took too long: Windows counted the program in front as frozen before the result "
        . "was there. The click took " (clicked - since) " ms")
    Eq(Visible(w), 1, "visible after a click on its tray icon")
    Eq(result, w, "in front after a click on its tray icon")

    MayTakeTheFront() {
        ; Shown without the app, in the same order as below, but with a healthy program in front.
        if (!T_InFront(inFront))
            return false
        DllCall("SetForegroundWindow", "Ptr", w)
        Sleep(20)
        return DllCall("GetForegroundWindow", "Ptr") == w
    }
    JustFrozen() {
        return T_FrozenState(inFront) == 1 && !DllCall("IsHungAppWindow", "Ptr", inFront)
    }
}
Test_HoldingTheDiagnosticKeysWritesOnce() {
    ; After T_KeysAreSeen() a red row is the app's, unless its message begins with "test setup".
    w := Victim("plain", 100, 100, "mtt diagnosed")[1]
    if (!T_KeysAreSeen(w))
        return
    saved := ClipboardAll()
    presses := 0, waitUntil := 0, written := "", afterwards := ""
    try {
        A_Clipboard := "before"
        T_KeyDown(VK_CONTROL), T_KeyDown(VK_ALT), T_KeyDown(VK_LWIN)
        if (!T_HoldZ("^!#", MorePresses, () => afterwards := A_Clipboard))
            return
    } finally {
        A_Clipboard := saved
    }
    Check(presses > 10, "test setup: only " presses " of 11 presses in 30 seconds")
    Eq(SubStr(written, 1, 27), "minimize-to-tray diagnostic", "start of the text on the clipboard")
    Eq(afterwards, "marker", "clipboard while the keys are still held")

    MorePresses() {
        if (presses = 1 && written = "") {
            text := A_Clipboard
            if (text = "before" && A_TickCount < waitUntil)     ; not written yet; after 20 s it never is
                return "wait"
            written := text
            A_Clipboard := "marker"
        }
        if (presses > 10)
            return "done"
        if (!presses)
            waitUntil := A_TickCount + 20000
        presses++
        return "press"
    }
}
Test_ShiftEscIsLeftToOtherPrograms() {
    ; It opens the task manager of Chrome and Edge.
    w := Victim("plain", 100, 100, "mtt gets the key")[1]
    if (!T_KeysAreSeen(w))
        return
    saved := ClipboardAll()
    handled := false
    try {
        A_Clipboard := "marker"
        T_KeyDown(VK_SHIFT), T_KeyDown(VK_ESCAPE), T_KeyUp(VK_ESCAPE)
        T_AfterTheKeys("+", () => handled := true)
        T_Wait(() => handled, "test setup: the key after Shift+Esc did not arrive")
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
Test_WindowForTrayMessagesIsThereAndHidden() {
    ; Visible, it would get the front when the last other window goes. Without a reference it would be gone.
    there := DllCall("IsWindow", "Ptr", scriptGuiHwnd) ? 1 : 0
    Eq(there, 1, "the window is there")
    if (!there)
        return
    Eq(WinGetClass(scriptGuiHwnd) " " WinGetTitle(scriptGuiHwnd), "AutoHotkeyGUI minimize-to-tray-stub", "class and title, by which other programs find it")
    Eq(Visible(scriptGuiHwnd), 0, "visible")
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
T_Responds(hwnd) {
    ; A healthy program can be slow on a busy computer, and the app calls it frozen after 2 s.
    T_Wait(() => Answers(), "test setup: the program does not answer within a second")

    Answers() {
        try
            SendMessage(0, 0, 0, , hwnd, , , , 1000)    ; WM_NULL
        catch
            return false
        return true
    }
}
T_Freeze(hwnd) {
    DllCall("PostMessageW", "Ptr", hwnd, "UInt", 0x8001, "Ptr", 0, "Ptr", 0)
    T_Wait(() => T_FrozenState(hwnd) == 1, "test setup: the program did not freeze")
}
T_FrozenState(hwnd) => DllCall("GetPropW", "Ptr", hwnd, "Str", "mtt-test-frozen", "Ptr")    ; 1 = frozen, 2 = no longer
T_StillFrozen(hwnd, noticed) {
    ; The app must be through while the program is still frozen, which it is for a minute; the app
    ; needs a few seconds. noticed: there is a sign that the app did not wait for the program. Then
    ; only a computer that stood still can have used up the minute.
    Check(T_FrozenState(hwnd) == 1, noticed ? "test setup: the app did not wait for the program, but this computer stood still for most of a minute"
        : "the app was held up until the program responded again")
}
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
    T_Responds(w)
    HideAndStash(w)
    Eq(Visible(w), 0, "test setup: hidden")
    T_Freeze(w)
    said := T_RescueLog(RestoreInEveryWay)
    T_StillFrozen(w, InStr(said, "is not responding"))
    Eq(Visible(w), 0, "visible while the program is frozen")
    Eq(Tracked(), 1, "tracked windows")
    Check(SavedHwnds().Has(w), "the window lost its record")
    StrReplace(said, " is not responding. Its window will come back when the app responds again.", , , &notices)
    Eq(notices, 3, "notices about a frozen program")
    Check(!InStr(said, "refused"), "log: " said)

    T_Wake(w)
    T_Wait(() => Visible(w), "the window did not come back by itself")
    T_Responds(w)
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
    T_StillFrozen(w, InStr(said, "is not responding"))
    Eq(Visible(w), 1, "visible")
    Eq(Groups.Count, 0, "tray groups")
    Eq(SavedHwnds().Count, 0, "windows in the state file")
    Check(InStr(said, " is not responding, so its window cannot be hidden now."), "log: " said)
}
T_FreezeUntilCovered(hwnd) {
    ; Freeze the program and wait until Windows has put its own window over the one in front. Returns
    ; that one, or 0. Windows does that when a program asks whether the window is hung, or when
    ; somebody clicks on it, and not by itself.
    standIn := 0
    if (!T_Wait(() => T_InFront(hwnd), "test setup: the window does not come to the front"))
        return 0
    T_Freeze(hwnd)
    T_Wait(() => Covered() || T_FrozenState(hwnd) != 1, "test setup: Windows shows no window of its own for the frozen one within a minute")
    Check(standIn && T_FrozenState(hwnd) == 1, "test setup: the program was awake again before Windows showed a window of its own for it")
    return standIn

    Covered() {
        DllCall("IsHungAppWindow", "Ptr", hwnd)
        front := DllCall("GetForegroundWindow", "Ptr"), cls := ""
        try cls := WinGetClass(front)
        if (cls !== "Ghost" || DllCall("HungWindowFromGhostWindow", "Ptr", front, "Ptr") != hwnd)
            return false
        standIn := front
        return true
    }
}
Test_StandInForAFrozenWindowMeansThatWindow() {
    ; After 5 seconds Windows covers a frozen window with one of its own, which then has the focus.
    global FROZEN_WINDOW_LOOKUP
    w := Victim("hang", 100, 100, "mtt frozen and covered")[1]
    T_Responds(w)
    program := WinGetProcessName(w)
    if (!(standIn := T_FreezeUntilCovered(w)))
        return
    said := T_RescueLog(MinimizeFocused)
    Says(program " is not responding", "Win+Shift+Z")
    said := T_RescueLog(ByRequest)
    Says(program " is not responding", "a request with the handle of Windows' window")
    lookup := FROZEN_WINDOW_LOOKUP
    FROZEN_WINDOW_LOOKUP := "user32\mtt-no-such-function"
    try
        said := T_RescueLog(() => HideAndStash(standIn))
    finally
        FROZEN_WINDOW_LOOKUP := lookup
    Says("That program is not responding", "when Windows does not say which window is frozen")
    T_StillFrozen(w, InStr(said, "is not responding"))
    Eq(Visible(w) " " Visible(standIn), "1 1", "the frozen window and Windows' own are visible")
    Eq(Groups.Count, 0, "tray groups")
    Eq(SavedHwnds().Count, 0, "windows in the state file")

    ByRequest() {
        Eq(OnHideHwndRequest(standIn, 0, 0, 0), 1, "the request is accepted")
        T_Wait(() => FileExist(RESCUE_LOG_FILE), "no notice after the request")
    }
    Says(start, how) {
        StrReplace(said, " " start ", so its window cannot be hidden now.", , , &notices)
        Check(notices == 1 && !InStr(said, "refused"), how ": expected one notice '" start " ...', log: " said)
    }
}
Test_ProgramsOwnWindowOfClassGhostIsHidden() {
    w := Victim("ghost", 100, 100, "mtt ghost story")[1]
    Eq(WinGetClass(w), "Ghost", "test setup: class")
    Check(!IsStandIn(w), "it counts as a window that Windows shows for a frozen one")
    T_PointAtTitle(w)
    Check(MouseOverTitleBar(), "its title bar is not recognized")
    Eq(T_RescueLog(() => HideAndStash(w)), "", "notices")
    Eq(Visible(w), 0, "visible after hide")
    Eq(Tracked(), 1, "tracked windows")
    ClickTray(WM_LBUTTONUP)
    Eq(Visible(w), 1, "visible after a click on its tray icon")
}
T_CloseWindows(hwnd, every, times) {
    ; Another program closes a window every so often from now on. Windows tells the app about each. Returns
    ; whether it has begun.
    Run('"' A_AhkPath '" "' T_VICTIM '" closing ' every " " times " " hwnd, , , &pid)
    T_Pids.Push(pid)
    return T_Wait(() => T_Closed(hwnd) >= 1, "test setup: the other program closes no windows")
}
T_Closed(hwnd) => DllCall("GetPropW", "Ptr", hwnd, "Str", "mtt-test-closed", "Ptr")
Test_QuestionToAFrozenProgramEndsWhileWindowsClose() {
    ; A question that starts its 2 s again after every closed window ends only when no more are
    ; closed. So the answer must be there before the other program is through with its 20.
    times := 20
    w := Victim("hang", 100, 100, "mtt frozen and asked")[1]
    T_Responds(w)
    Check(hWinEventHook, "test setup: the app does not listen for closed windows")
    if (!T_CloseWindows(w, 700, times))
        return
    T_Freeze(w)
    Check(!DllCall("IsHungAppWindow", "Ptr", w), "test setup: Windows counts the program as frozen already, so it was not really asked")
    before := T_Closed(w)
    Check(NotResponding(w), "a frozen program counts as healthy")
    after := T_Closed(w)
    Check(T_FrozenState(w) == 1, "test setup: the program was awake again before the answer came")
    Check(after > before, "test setup: no window was closed during the question, so this row proves nothing")
    Check(after < times, "the question ended only when the other program had stopped closing windows")
}
Test_QuestionForTheTitleBarEndsWhileWindowsClose() {
    ; The same for the question of 150 ms. When no window closes in that time, it is asked again.
    times := 300
    w := Victim("hang", 100, 100, "mtt frozen under the mouse")[1]
    T_Responds(w)
    Check(hWinEventHook, "test setup: the app does not listen for closed windows")
    if (!T_CloseWindows(w, 20, times))
        return
    T_Freeze(w)
    Loop {
        asked := !DllCall("IsHungAppWindow", "Ptr", w), before := T_Closed(w)
        answer := HitTest(w, A_TickCount + 150)
        after := T_Closed(w)
    } until (after > before || after >= times || !asked)
    Check(asked, "test setup: Windows counts the program as frozen already, so it was not really asked")
    Check(T_FrozenState(w) == 1, "test setup: the program was awake again before the question ended")
    Eq(answer, "", "answer of a frozen program")
    Check(after > before, "test setup: no window was closed during a question, so this row proves nothing")
    Check(after < times, "the question ended only when the other program had stopped closing windows")
}
Test_FrozenProgramInTheRescueDialogGoesToTheTray() {
    w := Victim("hang", 100, 100, "mtt frozen orphan")[1]
    T_Responds(w)
    T_Orphan([w])
    T_Freeze(w)
    said := T_RescueLog(OnRescueRestoreAll)
    T_StillFrozen(w, InStr(said, "is not responding"))
    Eq(Tracked(), 1, "tracked windows")
    Check(SavedHwnds().Has(w), "the window lost its record")
    Check(InStr(said, " is not responding. "), "log: " said)
}
Test_FrozenProgramDoesNotFreezeTheExit() {
    w := Victim("hang", 100, 100, "mtt frozen at exit")[1]
    T_Responds(w)
    HideAndStash(w)
    Eq(Visible(w), 0, "test setup: hidden")
    T_Freeze(w)
    T_Exit()
    T_StillFrozen(w, SavedHwnds().Has(w))       ; a window it had waited for would be shown, and have no record
    Check(SavedHwnds().Has(w), "a window that is still hidden lost its record")
    T_Wake(w)
    T_Wait(() => Visible(w), "the window did not come back by itself")
}
Test_ProgramIsFrozenFromTheFirstMomentOn() {
    ; Ask without a pause until Windows counts the program as frozen, after 5 seconds. Every answer
    ; must be yes, also to the question that is running at that moment. That it was running shows in
    ; its time: more than an instant. On a slow computer the moment can fall between two questions,
    ; so there are three tries.
    w := Victim("hang", 100, 100, "mtt frozen")[1]
    T_Responds(w)
    Check(!NotResponding(w), "a healthy program counts as frozen")
    counted := false, running := false, times := ""
    Loop 3 {
        T_Freeze(w)
        Loop {
            before := DllCall("IsHungAppWindow", "Ptr", w)
            start := A_TickCount
            yes := NotResponding(w)
            took := A_TickCount - start
            now := DllCall("IsHungAppWindow", "Ptr", w)
            if (T_FrozenState(w) != 1)      ; it woke up by itself after a minute, so that answer says nothing
                break
            Check(yes, "question " A_Index ", which took " took " ms: a frozen program counts as healthy")
        } until (now)
        if (T_FrozenState(w) == 1) {
            counted := true
            running := !before && took >= 100
            times .= (times = "" ? "" : ", ") . (before ? "no question" : took " ms")
            Check(NotResponding(w), "a program that Windows counts as frozen counts as healthy")
            T_Wake(w)
        }
        T_Wait(() => !NotResponding(w), "a program that responds again counts as frozen")
    } until (running)
    Check(counted, "test setup: Windows never counted the program as frozen within a minute")
    Check(running, "test setup: no question was running when Windows began to count the program as frozen, so this row did not see "
        . "that case. The last question before that took: " (times = "" ? "none" : times))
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
    T_Wait(() => !DllCall("IsWindow", "Ptr", w[2]), "test setup: the window does not close")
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
T_GoneText(isAdmin := A_IsAdmin, isOn := false) => isAdmin ? "Run on login does not work: it starts a copy of minimize-to-tray that is no longer there, and Windows did not allow the change."
    : isOn ? "Run on login starts a copy that is gone. To repair it, start minimize-to-tray again and answer Yes to Windows' question."
    : "Run on login starts a copy that is gone. To repair it, turn on Run as Administrator. You can turn that off again afterwards."
T_RefusedText(isAdmin := A_IsAdmin, isOn := false) => "Windows did not allow the Run on login task to be changed."
    . (isAdmin ? "" : isOn ? " Start minimize-to-tray again, answer Yes to Windows' question, and change it then." : " Turn on Run as Administrator, change it, then turn that off again.")
T_Told(log) => RegExMatch(log, "TOLD ([^`n]*)", &found) ? found[1] : ""        ; a notification cannot be seen from here; the log has its text
T_DeleteLoginTask() {
    svc := ComObject("Schedule.Service")
    svc.Connect()
    try svc.GetFolder("\").DeleteTask(SCHED_TASK_NAME, 0)
}
Test_LoginTaskOfAGoneCopyIsTold() {
    ; The step at the start. The tasks are real ones of this account; what Windows says to the change, and another account's task, are played.
    global SCHED_TASK_NAME, runOnLoginState, runAsAdminState, aboutRunOnLoginCb
    appTask := SCHED_TASK_NAME, gone := T_SANDBOX "\gone.exe", asked := 0, accepts := false
    SCHED_TASK_NAME := "minimize-to-tray-test", runAsAdminState := 0
    try {
        for row in [["refused", gone, false, LoginTaskThere, "1 0 0 " T_GoneText()], ["taken over", gone, true, LoginTaskThere, "1 1 1 "]
            , ["another copy, which is there", A_AhkPath, false, LoginTaskThere, "0 1 1 "]
            , ["another account's", gone, false, (*) => { account: "S-1-5-21-1-2-3-1002", program: gone }, "0 1 1 "]] {
            T_LoginTask(row[2])
            asked := 0, accepts := row[3], there := row[4], runOnLoginState := 1, aboutRunOnLoginCb := { Value: 1 }
            said := T_DiagLog(() => FollowLoginTask(true, Make, there))
            Eq(asked " " runOnLoginState " " aboutRunOnLoginCb.Value " " T_Told(said), row[5], "changes tried, state, switch in About and text, " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask, aboutRunOnLoginCb := 0, runOnLoginState := 0
        UpdateRunOnLoginUI()
    }
    ; The start itself cannot be played with a task, so look in the source that it takes this step, and once the log is there.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(RegExMatch(code, "\n    DiagInit\(\)\n    FollowLoginTask\(\)[ \t]*(;|\n)"), "the start does not call FollowLoginTask() right behind DiagInit()")

    Make(elevated) {
        asked++
        return accepts
    }
}
Test_RefusalSaysWhatToDo() {
    ; With Run as Administrator on and normal rights, Windows' question was not answered with Yes. The rights are played.
    global runAsAdminState
    try {
        for turnedOn in [0, 1] {
            for isAdmin in [0, 1] {
                for isDead in [0, 1] {
                    dead := isDead, rights := isAdmin
                    runAsAdminState := turnedOn
                    text := dead ? T_GoneText(rights, turnedOn) : T_RefusedText(rights, turnedOn)
                    Eq(T_Told(T_DiagLog(() => NotifyTaskFailed(dead, rights))), text, "text, setting " turnedOn ", administrator rights " rights ", program gone " dead)
                    Check(StrLen(text) <= 255, "longer than a notification can show: " text)
                }
            }
        }
    } finally {
        runAsAdminState := 0
    }
}
Test_RefusedOffInAboutLeavesTheOtherSetting() {
    ; Both switches of the About window at once. What Windows says to the change is played, the task that is there is a real one.
    ; The second switch is played, too: it stops the function there, so nothing here can restart the suite.
    global SCHED_TASK_NAME, runOnLoginState, runAsAdminState, aboutRunOnLoginCb, aboutRunAsAdminCb
    appTask := SCHED_TASK_NAME, switched := ""
    SCHED_TASK_NAME := "minimize-to-tray-test"
    try {
        for row in [["off refused, administrator on", A_ScriptFullPath, 1, 0, " 1 0 1 " T_RefusedText()]
            , ["off refused, administrator off", A_ScriptFullPath, 1, 1, " 1 1 1 " T_RefusedText(, true)]
            , ["on refused, administrator on", T_SANDBOX "\gone.exe", 0, 0, "1 0 0 1 " T_GoneText()]] {
            T_LoginTask(row[2])
            switched := "", runOnLoginState := row[3], runAsAdminState := row[4]
            aboutRunOnLoginCb := { Value: 1 - row[3] }, aboutRunAsAdminCb := { Value: 1 - row[4] }
            said := T_DiagLog(PressOK)
            StrReplace(said, "TOLD ", , , &times)
            Eq(switched " " runOnLoginState " " runAsAdminState " " times " " T_Told(said), row[5], "second switch, both settings, notifications and text, " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask, aboutRunOnLoginCb := 0, aboutRunAsAdminCb := 0, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI()
        UpdateRunAsAdminUI()
    }
    ; What comes behind the second switch ends the program, so look for it in the source.
    Check(InStr(T_Source("ApplyAboutAndClose"), "`n        setAdmin(pendingAdmin)`n    if (adminChanged) {`n        if (pendingAdmin && !A_IsAdmin)`n            RelaunchElevated()`n")
        , "no restart as administrator right behind the second switch")

    PressOK() {
        try ApplyAboutAndClose(Login, Admin)
        catch as e {
            if (e.Message != "second switch")
                throw e
        }
    }
    Login(enabled) => SetRunOnLogin(enabled, true, (*) => false, (*) => 0)      ; Windows refuses to make and to delete the task
    Admin(enabled) {
        switched := enabled
        throw Error("second switch")
    }
}
Test_RefusedTurningOnIsTold() {
    ; A click on "on". What Windows says to the change is played, the task that is there then is a real one.
    global SCHED_TASK_NAME, runOnLoginState, runAsAdminState
    appTask := SCHED_TASK_NAME, accepts := false
    SCHED_TASK_NAME := "minimize-to-tray-test", runAsAdminState := 0
    try {
        for row in [["a program that is gone", T_SANDBOX "\gone.exe", false, "0 " T_GoneText()], ["another copy, which is there", A_AhkPath, false, "1 " T_RefusedText()]
            , ["nothing, for there is no task", "", false, "0 " T_RefusedText()], ["this copy, without a refusal", A_ScriptFullPath, true, "1 "]] {
            T_DeleteLoginTask()
            if (row[2] != "")
                T_LoginTask(row[2])
            accepts := row[3], runOnLoginState := 0
            said := T_DiagLog(() => SetRunOnLogin(1, true, (*) => accepts))
            Eq(runOnLoginState " " T_Told(said), row[4], "state and text after a click, the task starts " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask, runOnLoginState := 0
        UpdateRunOnLoginUI()
    }
}
Test_LoginTaskOfAnotherAccountIsNotDead() {
    ; With administrator rights the app sees every account's tasks. Windows names the account in a task by its SID; a name counts as well.
    global SCHED_TASK_NAME
    appTask := SCHED_TASK_NAME, gone := T_SANDBOX "\gone.exe"
    for row in [[UserSid(), gone, 1], [EnvGet("USERDOMAIN") "\" A_UserName, gone, 1], ["S-1-5-21-1-2-3-1002", gone, 0], ["SYSTEM", gone, 0], ["mtt-no-such-domain\mtt-nobody", gone, 0], ["", gone, 0]
        , [UserSid(), A_AhkPath, 0], [UserSid(), "", 0]]
        Eq(LoginTaskIsDead({ account: row[1], program: row[2] }), row[3], "dead, a task of '" row[1] "' that starts '" row[2] "'")
    SCHED_TASK_NAME := "minimize-to-tray-test"
    try {
        T_LoginTask(gone)
        Eq(LoginTaskIsDead(), 1, "dead, a real task of this account, which Windows names '" LoginTaskThere().account "'")
        T_DeleteLoginTask()
        Eq(LoginTaskIsDead(), 0, "dead, without a task")
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask
    }
}
Test_LoginTaskWithoutAProgramMustBeThisAccounts() {
    ; The tasks are played.
    other := "S-1-5-21-1-2-3-1002"
    for row in [["no task", 0, "0 1"], ["this account's task without a program", { account: UserSid(), program: "" }, "0 1"]
        , ["another account's task without a program", { account: other, program: "" }, "0 0"]
        , ["another account's task that starts this program", { account: other, program: A_ScriptFullPath }, "0 1"]] {
        task := row[2]
        Eq(LoginTaskNeedsUpdate(false, (*) => task) " " LoginTaskNeedsUpdate(true, (*) => task), row[3], "normal and elevated, " row[1])
    }
}
Test_ReasonOfARefusedLoginTaskIsLogged() {
    ; Microsoft says of ITaskFolder that ".." cannot be used in a task's path, so Windows refuses this name.
    global SCHED_TASK_NAME
    appTask := SCHED_TASK_NAME, answer := ""
    SCHED_TASK_NAME := "minimize-to-tray-test\..\minimize-to-tray-test"
    try {
        said := T_DiagLog(() => answer := CreateOrUpdateScheduledTask(0, true))
        Eq(answer, false, "answer of the making")
        Check(RegExMatch(said, "LOGIN the login task could not be changed: \(0x[^`n]+`n$"), "log of the making: <" said ">")
        said := T_DiagLog(() => DeleteScheduledTask(true))
        Check(RegExMatch(said, "LOGIN the login task could not be removed: \(0x[^`n]+`n$"), "log of the deletion: <" said ">")
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask
    }
}
Test_FailedStartWithNormalRightsIsTold() {
    global runAsAdminState
    text := "Run as Administrator could not be turned off, because minimize-to-tray could not restart with normal rights. It is still on. Please try again."
    try {
        runAsAdminState := 0        ; as the click has left it
        said := T_DiagLog(() => RelaunchNonElevated((*) => Run(T_SANDBOX "\no such program.exe")))
        Eq(runAsAdminState " " cleanupRestoreOnExit " " T_Told(said), "1 1 " text, "setting, windows shown at the exit, and text")
        Check(RegExMatch(said, "ADMIN could not restart with normal rights: (?!Failed attempt)\S"), "Windows' reason in the log: <" said ">")
    } finally {
        runAsAdminState := 0
        UpdateRunAsAdminUI()
    }
}
Test_OnlyANoToWindowsQuestionIsSilent() {
    ; 1223 is Windows' number for a No. The question itself cannot be asked here.
    global runAsAdminState
    text := "Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again.", code := 0
    try {
        for row in [["a No", 1223, "0 1 ", ""], ["a refusal", 5, "0 1 " text, "error 5, The reason."], ["a program that is gone", 0, "0 1 " text, "error 2, "]] {
            code := row[2], runAsAdminState := 1
            said := T_DiagLog(() => RelaunchElevated(Fails))
            Eq(runAsAdminState " " cleanupRestoreOnExit " " T_Told(said), row[3], "setting, windows shown at the exit, and text after " row[1])
            Check(row[4] == "" ? said == "" : InStr(said, "ADMIN could not restart as administrator: " row[4]), "the log after " row[1] ": <" said ">")
        }
    } finally {
        runAsAdminState := 0
        UpdateRunAsAdminUI()
    }

    Fails(*) {
        if (!code)
            Run(T_SANDBOX "\no such program.exe")       ; Windows' own number, as Run() leaves it
        A_LastError := code
        throw Error("Launch Error (possibly related to RunAs):", , "The reason.`r`n")
    }
}
Test_TurnedOnWithNormalRightsLeavesTheLoginTask() {
    ; The elevated copy that comes next raises the task. The rights and what Windows says to a change are played, and that it
    ; names no task; the setting goes to a registry key of the tests.
    global APP_REG_KEY, runOnLoginState, runAsAdminState
    appKey := APP_REG_KEY, asked := 0
    APP_REG_KEY := "HKEY_CURRENT_USER\Software\minimize-to-tray-test"
    try {
        for row in [["normal, on", false, 1, "0 1 "], ["normal, off", false, 0, "1 0 " T_RefusedText(false)]
            , ["elevated, on", true, 1, "1 1 " T_RefusedText(true)], ["elevated, off", true, 0, "1 0 " T_RefusedText(true)]] {
            elevated := row[2], enabled := row[3]
            asked := 0, runOnLoginState := 1, runAsAdminState := enabled ? 0 : 1
            said := T_DiagLog(() => SetRunAsAdmin(enabled, , true, Refuses, (*) => 0, elevated))
            Eq(asked " " runAsAdminState " " T_Told(said), row[4], "changes tried, setting and text, " row[1])
            Eq(RegRead(APP_REG_KEY, APP_RUNAS_REG_VALUE, "none"), enabled, "setting in the registry, " row[1])
        }
    } finally {
        try RegDeleteKey(APP_REG_KEY)
        APP_REG_KEY := appKey, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunAsAdminUI()
    }

    Refuses(*) {
        asked++
        return false
    }
}
Test_SettingLeavesTheTaskOfAnotherAccount() {
    ; Run as Administrator is switched in an elevated copy, which sees the tasks of every account. The tasks, the rights and
    ; the change are played; the setting goes to a registry key of the tests.
    global APP_REG_KEY, runOnLoginState, runAsAdminState
    appKey := APP_REG_KEY, asked := 0
    APP_REG_KEY := "HKEY_CURRENT_USER\Software\minimize-to-tray-test"
    try {
        for row in [["another account's task, on", "S-1-5-21-1-2-3-1002", 1, "0 1 "], ["another account's task, off", "S-1-5-21-1-2-3-1002", 0, "0 0 "]
            , ["this account's task, on", UserSid(), 1, "1 1 "], ["this account's task, off", UserSid(), 0, "1 0 "]] {
            task := { account: row[2], program: A_ScriptFullPath }, enabled := row[3]
            asked := 0, runOnLoginState := 1, runAsAdminState := enabled ? 0 : 1
            said := T_DiagLog(() => SetRunAsAdmin(enabled, , true, Accepts, (*) => task, true))
            Eq(asked " " runAsAdminState " " T_Told(said), row[4], "changes made, setting and text, " row[1])
            Eq(RegRead(APP_REG_KEY, APP_RUNAS_REG_VALUE, "none"), enabled, "setting in the registry, " row[1])
        }
    } finally {
        try RegDeleteKey(APP_REG_KEY)
        APP_REG_KEY := appKey, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunAsAdminUI()
    }

    Accepts(*) {
        asked++
        return true
    }
}
Test_FailedRestartAsAdministratorLeavesTheLoginTask() {
    ; As the row above. The click on "on" has not changed the task, so the way back does not either.
    global APP_REG_KEY, runOnLoginState, runAsAdminState
    appKey := APP_REG_KEY, asked := 0, code := 0
    APP_REG_KEY := "HKEY_CURRENT_USER\Software\minimize-to-tray-test"
    text := "Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again."
    try {
        for row in [["a No", 1223, "0 0 0 "], ["a refusal", 5, "0 0 1 " text]] {
            code := row[2], asked := 0, runOnLoginState := 1, runAsAdminState := 1
            said := T_DiagLog(() => RelaunchElevated(Fails, true, Refuses))
            StrReplace(said, "TOLD ", , , &times)
            Eq(asked " " runAsAdminState " " times " " T_Told(said), row[3], "changes tried, setting, notifications and text after " row[1])
            Eq(RegRead(APP_REG_KEY, APP_RUNAS_REG_VALUE, "none"), 0, "setting in the registry after " row[1])
        }
    } finally {
        try RegDeleteKey(APP_REG_KEY)
        APP_REG_KEY := appKey, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunAsAdminUI()
    }

    Refuses(*) {
        asked++
        return false
    }
    Fails(*) {
        A_LastError := code
        throw Error("Launch Error (possibly related to RunAs):", , "The reason.`r`n")
    }
}
Test_TurnedOnTakesOverTheTaskOfAnotherCopy() {
    ; The start of the elevated copy after a click on "on", and without one. The tasks are real ones of this account; the
    ; rights, what Windows says to the change, and another account's tasks, are played.
    global SCHED_TASK_NAME, runOnLoginState, runAsAdminState, aboutRunOnLoginCb
    appTask := SCHED_TASK_NAME, gone := T_SANDBOX "\gone.exe", made := "", accepts := false
    theirs := (*) => { account: "S-1-5-21-1-2-3-1002", program: A_AhkPath }
    theirsForThisCopy := (*) => { account: "S-1-5-21-1-2-3-1002", program: A_ScriptFullPath }
    SCHED_TASK_NAME := "minimize-to-tray-test"
    try {
        for row in [["after the click", A_AhkPath, LoginTaskThere, true, true, true, "1 1 1 0 "]
            , ["without a click", A_AhkPath, LoginTaskThere, false, true, true, " 1 1 0 "]
            , ["after the click, another account's", A_AhkPath, theirs, true, true, true, " 1 1 0 "]
            , ["without a click, another account's that starts this program", A_AhkPath, theirsForThisCopy, false, true, true, " 1 1 0 "]
            , ["after the click, with normal rights", A_AhkPath, LoginTaskThere, true, false, true, " 1 1 0 "]
            , ["after the click, refused", A_AhkPath, LoginTaskThere, true, true, false, "1 1 1 1 " T_RefusedText(true)]
            , ["after the click, refused, its program is gone", gone, LoginTaskThere, true, true, false, "1 0 0 1 " T_GoneText(true)]] {
            T_LoginTask(row[2])
            there := row[3], isClick := row[4], isAdmin := row[5], accepts := row[6]
            made := "", runOnLoginState := 1, runAsAdminState := 1, aboutRunOnLoginCb := { Value: 1 }
            said := T_DiagLog(() => FollowLoginTask(true, Make, there, isClick, isAdmin))
            StrReplace(said, "TOLD ", , , &times)
            Eq(made " " runOnLoginState " " aboutRunOnLoginCb.Value " " times " " T_Told(said), row[7], "task made as administrator, state, switch in About, notifications and text, " row[1])
            Eq(LoginTaskThere().program, row[2], "program of the task that Windows has, " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask, aboutRunOnLoginCb := 0, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI()
    }

    Make(elevated) {
        made .= elevated
        return accepts
    }
}
Test_OnlyAClickPassesTheWordForTheLoginTask() {
    ; The two callers of RelaunchElevated() ask A_IsAdmin and end the program, and so does the start: look in the source for them.
    global runAsAdminState
    word := "/takelogintask", started := ""
    try {
        T_DiagLog(() => RelaunchElevated(Fails))
        Eq(started, '*RunAs "' A_ScriptFullPath '" /elevating ' word, "start after a click")
    } finally {
        runAsAdminState := 0
        UpdateRunAsAdminUI()
    }
    for name in ["HandleRunAsAdminToggle", "ApplyAboutAndClose"]
        Check(InStr(T_Source(name), " RelaunchElevated()"), name "() does not restart the app with RelaunchElevated()")
    Check(InStr(T_Source("FollowLoginTask"), 'HasArg("' word '")'), "FollowLoginTask() does not read the word")
    code := FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8")
    StrReplace(code, word, , , &places)
    Eq(places, 2, "places with the word: RelaunchElevated() and FollowLoginTask()")
    Check(InStr(code, "Run('*RunAs `"' A_ScriptFullPath '`" /elevating' (HasArg("), "test setup: the start as administrator of the app's own accord")

    Fails(command) {
        started := command
        A_LastError := 1223
        throw Error("Launch Error (possibly related to RunAs):", , "The reason.`r`n")
    }
}
Test_InstallingLeavesTheTaskOfAnotherAccount() {
    ; The first install makes the login task with MakeLoginTask(). The tasks and the making are played.
    made := ""
    for row in [["no task", 0, "0", 1], ["this account's task", { account: UserSid(), program: A_AhkPath }, "0", 1]
        , ["another account's task", { account: "S-1-5-21-1-2-3-1002", program: A_ScriptFullPath }, "", 0]] {
        task := row[2], made := ""
        answer := MakeLoginTask(Make, (*) => task)
        Eq(made "|" (answer ? 1 : 0), row[3] "|" row[4], "task made with these rights, and answer, " row[1])
    }
    ; The hook ends the program, so look for it in the source.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(RegExMatch(code, 's)\n    if \(arg = "--veloapp-install"\) \{.*?\n    \}', &hook), "test setup: no install hook")
    Check(hook && InStr(hook[0], "`n            try MakeLoginTask()`n"), "the install hook does not make the task with MakeLoginTask()")
    Check(hook && !InStr(hook[0], "CreateOrUpdateScheduledTask"), "the install hook makes the task without a look at whose it is")

    Make(elevated) {
        made .= elevated
        return true
    }
}
Test_OldRunValueLeavesTheTaskOfAnotherAccount() {
    ; Versions before 1.0.8 started the app at login with a value in the Run key. The tasks and the making are played, the
    ; value is in a registry key of the tests.
    global RUN_REG_KEY
    appKey := RUN_REG_KEY, asked := 0, accepts := false, mine := { account: UserSid(), program: A_AhkPath }
    RUN_REG_KEY := "HKEY_CURRENT_USER\Software\minimize-to-tray-test"
    try {
        for row in [["no task", "C:\old.exe", 0, true, "1 gone"], ["this account's task", "C:\old.exe", mine, true, "1 gone"]
            , ["no task, refused", "C:\old.exe", 0, false, "1 C:\old.exe"]
            , ["another account's task", "C:\old.exe", { account: "S-1-5-21-1-2-3-1002", program: A_ScriptFullPath }, true, "0 C:\old.exe"]
            , ["no old value", "", 0, true, "0 gone"]] {
            try RegDeleteKey(RUN_REG_KEY)
            if (row[2] != "")
                RegWrite(row[2], "REG_SZ", RUN_REG_KEY, RUN_REG_VALUE)
            task := row[3], accepts := row[4], asked := 0
            MoveRunValueToLoginTask(Make, (*) => task)
            Eq(asked " " RegRead(RUN_REG_KEY, RUN_REG_VALUE, "gone"), row[5], "changes tried and old value, " row[1])
        }
    } finally {
        try RegDeleteKey(RUN_REG_KEY)
        RUN_REG_KEY := appKey
    }
    ; Only the packed app does it at its start, so look for that in the source.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(InStr(code, "`n    if (A_IsCompiled)`n        MoveRunValueToLoginTask()`n"), "the start does not call MoveRunValueToLoginTask()")

    Make(*) {
        asked++
        return accepts
    }
}
Test_LoginTaskNamesTheAccountOfTheUser() {
    out := T_SANDBOX "\whoami.txt"
    T_RunToEnd(A_ComSpec ' /c whoami.exe /user /fo csv /nh > "' out '"', "Hide")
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
T_Source(name) {
    ; The text of one function of the app.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    return RegExMatch(code, "ms)^" name "\(.*?^\}", &found) ? found[0] : ""
}
Test_TimesInTheLogsIgnoreTheUsersCalendar() {
    ; The suite cannot switch the calendar of Windows, so look in the source that FormatTime() does not write them.
    said := T_RescueLog(() => LogRescue("a line"))
    Check(RegExMatch(said, "^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ a line`n$"), "a line of rescue.log: <" said ">")
    said := T_DiagLog(() => DiagLog("a line"))
    Check(RegExMatch(said, "^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d  a line`n$"), "a line of tray-diag.log: <" said ">")
    for name in ["LogRescue", "DiagLog"] {
        code := T_Source(name)
        Check(code != "", "test setup: no function " name)
        Check(!InStr(code, "FormatTime(A_Now"), "the time is written with FormatTime() in " name "()")
    }
}
Test_LogDoesNotNameTheAccount() {
    ; People send the log with a report. The folders are played: their names have what a regular expression would take for
    ; signs of its own (\E and a dot), and letters that are not in ASCII.
    profile := EnvGet("USERPROFILE"), folder := "C:\Users\Erik.B", jose := "C:\Users\Jos" Chr(0xE9)
    try {
        for row in [[folder, "in " folder, "in %USERPROFILE%"]
            , [folder, '"' folder '\AppData\Local\a.exe" is not there', '"%USERPROFILE%\AppData\Local\a.exe" is not there']
            , [folder, "Access to '" folder "' is denied, not to " folder ".", "Access to '%USERPROFILE%' is denied, not to %USERPROFILE%."]
            , [folder, folder " is not there", "%USERPROFILE% is not there"]
            , [folder, "c:\users\ERIK.b\a and " folder "\b", "%USERPROFILE%\a and %USERPROFILE%\b"]
            , [jose, "C:\USERS\JOS" Chr(0xC9) "\a", "%USERPROFILE%\a"]] {
            EnvSet("USERPROFILE", row[1])
            Eq(Logged(row[2]), row[3], "log of <" row[2] ">")
        }
        EnvSet("USERPROFILE", folder)
        for other in ["C:\Users\Erik.Bo", "C:\Users\Erik.B2", "C:\Users\Erik.B.PC", "C:\Users\Erik.B-2", "C:\Users\Erik.B Smith", folder Chr(0xE9), "C:\Users\ErikxB"]
            Eq(Logged(other "\a"), other "\a", "log of another folder, <" other ">")
        EnvSet("USERPROFILE", "")
        Eq(Logged(folder "\a"), folder "\a", "log without the variable")
    } finally {
        EnvSet("USERPROFILE", profile)
    }

    Logged(line) => RTrim(SubStr(T_DiagLog(() => DiagLog(line)), 22), "`n")     ; without the time and the two spaces behind it
}
Test_RescueLogDoesNotNameTheAccount() {
    ; As the row above, with the text of a failed write. A line break becomes a space, but is not one in the name of a folder.
    profile := EnvGet("USERPROFILE"), folder := "C:\Users\Erik.B"
    try {
        EnvSet("USERPROFILE", folder)
        for row in [["MoveFileExW failed: 5 (dst=" folder "\AppData\Local\hidden.json)", "MoveFileExW failed: 5 (dst=%USERPROFILE%\AppData\Local\hidden.json)"]
            , ["Not in " folder "`r`nSee logs\a", "Not in %USERPROFILE% See logs\a"]
            , ["Not in C:\Users\Erik.Bo\a", "Not in C:\Users\Erik.Bo\a"]]
            Eq(Logged(row[1]), row[2], "rescue.log of <" row[1] ">")
        EnvSet("USERPROFILE", "")
        Eq(Logged(folder "\a"), folder "\a", "rescue.log without the variable")
    } finally {
        EnvSet("USERPROFILE", profile)
    }

    Logged(line) => RTrim(SubStr(T_RescueLog(() => LogRescue(line)), 22), "`n")     ; without the time and the space behind it
}
Test_LineBreakBehindTheFolderHidesTheNameToo() {
    ; The log has a text of several lines in one. The space that a break becomes is not one in the name of the folder.
    profile := EnvGet("USERPROFILE"), text := "Not in C:\Users\Erik.B`r`nSee logs\a"
    try {
        EnvSet("USERPROFILE", "C:\Users\Erik.B")
        said := T_DiagLog(() => DiagLog(OneLine(text)))
        Check(InStr(said, "  Not in %USERPROFILE% See logs\a`n"), "log of OneLine(): <" said ">")
        said := T_DiagLog(() => OnUpdateChecked({ status: "error", version: "", text: text }))
        Check(InStr(said, "UPDATE-CHECK failed: Not in %USERPROFILE% See logs\a`n"), "log of a failed update check: <" said ">")
    } finally {
        EnvSet("USERPROFILE", profile)
    }
}
Test_TimeOfTheDiagnosticIgnoresTheUsersCalendar() {
    code := T_Source("DumpActiveWindow")
    Check(InStr(code, '"Captured:        " '), "test setup: the diagnostic has no time")
    Check(InStr(code, '"Captured:        " IsoUtc(A_NowUTC) '), "the time is not written with IsoUtc()")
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
        T_RunToEnd(Format('"{1}" /ErrorStdOut "{2}\start.ahk" {3}', A_AhkPath, A_ScriptDir, args))
        Eq(FileExist(out) ? FileRead(out) : "nothing", expected, "A_IsSuspended at the exit of a start with '" args "'")
    }
    EnvSet("LOCALAPPDATA", T_SANDBOX)
}
Test_StartOffersAWindowThatWasLeftHidden() {
    ; The whole app as a program of its own, once in each theme. It is a copy that reads its settings from
    ; a registry key of the tests, so the user's own stay as they are. Its last line writes the theme it
    ; has to a file: that line runs when the start has come to its end.
    key := "HKEY_CURRENT_USER\Software\minimize-to-tray-test"
    folder := T_SANDBOX "\whole-start", app := folder "\app.ahk"
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), '"' APP_REG_KEY '"', '"' key '"', , &places)
    Eq(places, 1, "test setup: places with the name of the settings key")
    if (places != 1)
        return
    try {
        DirCreate(folder "\bilbospocketses\minimize-to-tray")
        FileAppend(code '`nFileAppend(themeState, EnvGet("MTT_TEST_OUT"))`n', app, "UTF-8")
        for theme in ["dark", "light"] {
            RegWrite(theme, "REG_SZ", key, APP_THEME_REG_VALUE)
            T_StartWithAWindowLeftHidden(app, folder, theme)
        }
    } finally {
        try RegDeleteKey(key)
        try DirDelete(folder, true)
    }
}
T_StartWithAWindowLeftHidden(app, folder, theme) {
    w := Victim("plain", 100, 100, "mtt left hidden " theme)[1]
    HideAndStash(w)
    Eq(Visible(w), 0, "test setup: visible after the hide")
    FileCopy(HIDDEN_STATE_FILE, folder "\bilbospocketses\minimize-to-tray\hidden.json", true)
    UntrackWindow(w)            ; from here on only the app's own list has it
    out := folder "\theme.txt", dialog := 0, box := 0, pid := 0
    try FileDelete(out)
    EnvSet("LOCALAPPDATA", folder)
    EnvSet("MTT_TEST_OUT", out)
    try
        Run(Format('"{1}" "{2}"', A_AhkPath, app), , , &pid)
    finally
        EnvSet("LOCALAPPDATA", T_SANDBOX)
    T_Pids.Push(pid)
    try {
        T_Wait(ShowsSomething, theme ": the app shows nothing")
        Check(dialog, theme ": 'Restore hidden windows' does not come. The app shows: <" T_TextOf(box) ">")
        if (!dialog)
            return              ; to the finally below
        pressed := 0
        for control in WinGetControlsHwnd(dialog) {
            if (ControlGetText(control) == "Restore &All") {
                ControlClick(control), pressed := 1
                break           ; the dialog closes now
            }
        }
        Eq(pressed, 1, theme ": buttons 'Restore All'")
        T_Wait(() => Visible(w), theme ": 'Restore All' does not show the window")
        T_Wait(() => !DllCall("IsWindow", "Ptr", dialog), theme ": the dialog does not close")
        T_Wait(() => Said() != "", theme ": the start does not come to its end")
        Eq(Said(), theme, "test setup: theme of the app")
        box := T_OnScreen(pid, "#32770")
        Check(!box, theme ": the app shows a message: <" T_TextOf(box) ">")
        ; It ends by itself when it is asked to, and takes its tray icon along.
        DllCall("PostMessageW", "Ptr", WinExist("ahk_class AutoHotkey ahk_pid " pid), "UInt", 0x10, "Ptr", 0, "Ptr", 0)     ; WM_CLOSE
        T_Wait(() => !ProcessExist(pid), theme ": the app does not end")
    } finally {
        try ProcessClose(pid)
        T_Wait(() => !ProcessExist(pid), "test setup: the app still runs after it was killed")
        T_Pids.Pop()
    }

    ShowsSomething() {
        dialog := T_OnScreen(pid, "AutoHotkeyGUI", "Restore hidden windows"), box := T_OnScreen(pid, "#32770")
        return dialog || box || !ProcessExist(pid)
    }
    Said() {
        try return FileRead(out, "UTF-8")       ; the app may be writing it
        return ""
    }
}
T_OnScreen(pid, cls, title := "") {
    ; The window of that program that can be seen, or 0. An empty title stands for any.
    for hwnd in WinGetList("ahk_class " cls " ahk_pid " pid) {
        try {
            if (Visible(hwnd) && (title == "" || WinGetTitle(hwnd) == title))
                return hwnd
        }
    }
    return 0
}
T_TextOf(hwnd) {
    ; All the text in a window, in one line.
    if (!hwnd)
        return "nothing"
    try return Trim(RegExReplace(WinGetText(hwnd), "\R+", " / "), " /")
    return "a window that cannot be read"
}
Test_GlobalsHaveTheirFirstValueBeforeTheStart() {
    ; Initialize() can already show a dialog, whose messages reach functions that read the globals. A
    ; line that begins at the left margin stands outside every function.
    call := 0, found := 0
    for lineNumber, line in StrSplit(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`n", "`r") {
        if (!call && RegExMatch(line, "^Initialize\(\)\s*$"))
            call := lineNumber
        if (!RegExMatch(line, "i)^(global\s+)?[a-z_]\w*\s*:="))
            continue
        found += 1
        Check(!call, "line " lineNumber " gives a first value after the call of Initialize() in line " call ": " line)
    }
    Check(call, "the call of Initialize() was not found")
    Check(found >= 73, "only " found " first values were found. There were 73 when this row was written: when one was removed, lower that number here")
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
Test_IconThatAppearsDuringTheWaitIsUsed() {
    ; As above, but the icon is not there yet when the first call has failed, only 150 ms later. So
    ; the app has to wait before it looks. Without a window for its messages no icon can be added,
    ; which makes the app's own tries fail until then. RegisterTrayGroup() is critical, so no timer
    ; of AutoHotkey runs in it, but one of Windows does while it sleeps.
    ;
    ; An app that does not wait shows its message at once. After 900 ms or more the app did wait,
    ; and this computer stood still; the message then begins with "test setup".
    global scriptGuiHwnd
    w := Victim("plain", 100, 100, "mtt icon during the wait")[1]
    messages := scriptGuiHwnd, uid := nextTrayUid, icon := DllCall("LoadIconW", "Ptr", 0, "Ptr", 32512, "Ptr")
    due := "", ran := false, firstTry := 0, added := 0, wasCritical := A_IsCritical
    onTick := CallbackCreate(Tick, "F", 4)      ; never freed: Windows can have one more call under way
    timer := DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 20, "Ptr", onTick, "Ptr")
    try {
        due := NoteRun
        Critical("On")
        Sleep(500)
        Critical(wasCritical)
        due := ""
        Check(ran, "test setup: no timer of Windows runs while a critical thread sleeps")
        if (!ran)
            return
        scriptGuiHwnd := 0
        Check(!ShellNotifyAdd(uid, icon, "mtt icon during the wait"), "test setup: an icon without a window was added")
        due := AddLate
        start := A_TickCount
        said := T_HideAndListen(w)
        took := A_TickCount - start
        Eq(said, "", (took >= 900 ? "test setup: this computer stood still: " : "") "message shown, " took " ms after the start of the hide")
        Check(added, "the app went on without an icon")
        Eq(Visible(w), 0, "visible after hide")
        Eq(Groups.Count, 1, "tray groups")
        ClickTray(WM_LBUTTONUP)
        Eq(Visible(w), 1, "visible after a click on the icon")
        Eq(Groups.Count, 0, "tray groups left")
    } finally {
        Critical(wasCritical)
        due := ""
        DllCall("KillTimer", "Ptr", 0, "Ptr", timer)
        scriptGuiHwnd := messages
        ShellNotifyDelete(uid)
    }

    Tick(hwnd, msg, id, time) {
        if (due)
            due()
    }
    NoteRun() {
        ran := true
    }
    AddLate() {
        ; The app takes the next number just before its first try.
        if (nextTrayUid == uid || added)
            return
        if (!firstTry)
            firstTry := A_TickCount
        if (A_TickCount - firstTry < 150)
            return
        scriptGuiHwnd := messages
        added := ShellNotifyAdd(uid, icon, "mtt icon during the wait")
    }
}
T_HideAndListen(hwnd) {
    ; Hide the window, close a message box that comes, and return its text.
    said := ""
    SetTimer(CloseMessage, 50)
    try
        HideAndStash(hwnd)
    finally
        SetTimer(CloseMessage, 0)
    return said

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
T_Pixels(x, y, w, h) {
    ; The colors on the screen there, line by line, as 0xRRGGBB.
    screen := DllCall("GetDC", "Ptr", 0, "Ptr"), copy := DllCall("CreateCompatibleDC", "Ptr", screen, "Ptr")
    bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screen, "Int", w, "Int", h, "Ptr"), was := DllCall("SelectObject", "Ptr", copy, "Ptr", bitmap, "Ptr")
    copied := DllCall("BitBlt", "Ptr", copy, "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr", screen, "Int", x, "Int", y, "UInt", 0x00CC0020)     ; SRCCOPY
    DllCall("SelectObject", "Ptr", copy, "Ptr", was)
    info := Buffer(40, 0), bits := Buffer(w * h * 4, 0), colors := []           ; BITMAPINFOHEADER, 32 bits for each pixel, from the top
    NumPut("UInt", 40, "Int", w, "Int", -h, "UShort", 1, "UShort", 32, info)
    lines := DllCall("GetDIBits", "Ptr", copy, "Ptr", bitmap, "UInt", 0, "UInt", h, "Ptr", bits, "Ptr", info, "UInt", 0)
    DllCall("DeleteObject", "Ptr", bitmap), DllCall("DeleteDC", "Ptr", copy), DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
    if (!copied || lines != h)
        throw Error("test setup: the screen cannot be read")
    Loop w * h
        colors.Push(NumGet(bits, (A_Index - 1) * 4, "UInt") & 0xFFFFFF)
    return colors
}
T_Contrast(a, b) {
    ; From 1, the same, to 21, black on white: the ratio that WCAG 2 goes by. It wants 4.5 for text.
    part(value) => (value /= 255, value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4)
    light(color) => 0.2126 * part(color >> 16) + 0.7152 * part(color >> 8 & 0xFF) + 0.0722 * part(color & 0xFF) + 0.05
    return Max(light(a), light(b)) / Min(light(a), light(b))
}
T_SamePixels(a, b) {
    if (a.Length != b.Length)
        return false
    for i, color in a
        if (color != b[i])
            return false
    return true
}
T_LooksAtCheckbox(ctrl, theme, which) {
    ; What the person sees of it. By contrast, not by color: Windows smooths letters.
    ; While Windows opens a window, it changes the picture for a moment. The person sees the finished one, so only a picture that stands still counts.
    static ENOUGH := 20         ; pixels. A label has several hundred
    static STILL := 120         ; ms. A_TickCount goes in steps of up to 16, so these are 100 at least
    what := "'" ctrl.Text "' in the " theme " theme, " which " look", back := Integer("0x" GetThemePalette(theme).bg), colors := []
    before := [], since := 0, onBack := false, moved := false
    focused := "test setup: " what ": it has the focus, whose rectangle would count as letters", hasFocus := ctrl.Focused
    if (hasFocus)
        return Check(false, focused)
    rect := Buffer(16, 0), DllCall("GetWindowRect", "Ptr", ctrl.Hwnd, "Ptr", rect)
    x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int"), w := NumGet(rect, 8, "Int") - x, h := NumGet(rect, 12, "Int") - y
    for place in [0.05, 0.3, 0.5, 0.7, 0.95] {
        over := DllCall("WindowFromPoint", "Int64", Integer(y + h // 2) << 32 | Integer(x + w * place) & 0xFFFFFFFF, "Ptr")
        if (over != ctrl.Hwnd)
            return Check(false, what ": something covers it: " over " '" WinGetTitle("ahk_id " over) "'")
    }
    onScreen() {
        wasCritical := Critical(-1), same := 0          ; nothing is drawn between the two, so no half of a drawing is read
        began := A_TickCount, now := Buffer(16, 0)
        try {
            DllCall("dwmapi\DwmFlush")
            colors := T_Pixels(x, y, w, h), hasFocus := ctrl.Focused
            DllCall("GetWindowRect", "Ptr", ctrl.Hwnd, "Ptr", now)
        } finally
            Critical(wasCritical)
        moved := (NumGet(now, 0, "Int64") != NumGet(rect, 0, "Int64") || NumGet(now, 8, "Int64") != NumGet(rect, 8, "Int64"))
        if (hasFocus || moved)
            return true         ; no use to wait
        for color in colors
            same += (color == back)
        onBack := (same * 3 > colors.Length)
        if (!T_SamePixels(colors, before))
            before := colors, since := A_TickCount      ; the first picture of its kind: the time after it, and before each later one
        return onBack && began - since >= STILL
    }
    if (!T_Wait(onScreen, what ": there is no finished picture of it"))
        return Check(false, what ": " (onBack ? "its picture does not stand still" : "it is not drawn on the background of that theme"))
    if (hasFocus)
        return Check(false, focused)
    if (moved)
        return Check(false, "test setup: " what ": it was moved or resized while the test looked at it")
    box := 0, label := 0, clear := 0, best := 1, dark := 0, black := 1, places := ""
    for i, color in colors {
        ratio := T_Contrast(color, back)
        if (Mod(i - 1, w) < h) {        ; the box and the gap behind it are about as wide as the line is high
            box += (ratio >= 2)
            continue
        }
        label += (ratio >= 1.1), clear += (ratio >= 4.5), best := Max(best, ratio)
        if (theme = "dark" && ratio >= 1.1 && T_Contrast(color, 0) < T_Contrast(back, 0)) {     ; darker. Black has 1.27 here
            dark += 1, black := Max(black, ratio)
            if (dark <= 20)
                places .= Format(" | {},{} {:06X}", Mod(i - 1, w), (i - 1) // w, color)
        }
    }
    Check(box >= ENOUGH, what ": no box is drawn, " box " pixels")
    if (label < ENOUGH)
        return Check(false, what ": no label is drawn, " label " pixels")
    if (clear < ENOUGH)
        return Check(false, what ": the label cannot be read: contrast " Round(best, 1) " to its background, 4.5 is wanted (" clear " of " label " pixels have it)")
    ; A light label that lies just over the black one of Windows leaves no pixel darker than the background; one pixel beside it, dozens.
    Check(!dark, what ": the black label of Windows shows beside the light one: " dark " pixels are darker than the background, contrast up to " Round(black, 2) places)
}
Test_AboutLabelsCanBeReadInBothThemes() {
    global themeState
    was := themeState, themeState := "dark"
    ApplyAppDarkMode(themeState), ShowAbout()
    try {
        aboutControlRefs["okButton"].Focus()            ; no focus rectangle among the pixels
        for theme in ["dark", "light", "dark"] {        ; the second and the third while the window is open
            which := ["first", "second", "third"][A_Index]
            if (A_Index > 1)
                ToggleTheme()
            Eq(themeState, theme, "test setup: theme, " which " look")
            for ctrl in [aboutRunOnLoginCb, aboutRunAsAdminCb]
                T_LooksAtCheckbox(ctrl, theme, which)
        }
    } finally {
        CloseAbout()
        themeState := was, ApplyAppDarkMode(themeState)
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
Test_DialogsAnswerWhileTheyAreBuilt() {
    ; A click in the tray menu can come in the middle of it: "Exit" asks how many windows wait in the
    ; rescue dialog, and a change of the theme goes through every dialog there is. Here the building itself
    ; asks: the list of windows when its length is read for the dialog's text, and in the other two dialogs
    ; the first font that is set.
    global UpdateVersion := "9.9.9"
    waiting := "", themed := "", putBack := ""
    survivors := T_AskedList()
    survivors.Push(T_Record(5), T_Record(6))
    for entry in survivors
        entry.hiddenAt := "2026-12-25T01:02:03Z"
    survivors.onLength := AskRescue
    w := Victim("plain", 100, 100, "mtt while built")
    HideAndStash(w[1])
    Eq(Tracked(), 1, "test setup: tracked windows")
    try {
        ShowRescueDialog(survivors)
        Eq(waiting, 2, "rescue dialog: windows that wait in it, asked while it is built")
        Eq(themed, "done", "rescue dialog: a change of the theme while it is built")
        CloseRescue()

        putBack := T_AtTheNextFont(() => themed := T_SaidBy(() => (ApplyThemeToUpdateDialog(), "done"))), themed := "not asked"
        ShowUpdateDialog()
        Eq(themed, "done", "update dialog: a change of the theme while it is built")
        putBack()

        Eq(Tracked(), 1, "test setup: tracked windows before the exit dialog")
        if (Tracked()) {        ; without a window in the tray it would end this program
            putBack := T_AtTheNextFont(() => themed := T_SaidBy(() => (ApplyThemeToExitDialog(), "done"))), themed := "not asked"
            ConfirmExitFromMenu()
            Eq(themed, "done", "exit dialog: a change of the theme while it is built")
        }
    } finally {
        if (putBack)
            putBack()
        CloseRescue()
        CloseUpdateDialog()
        CloseExitDialog()
    }

    AskRescue() {
        waiting := T_SaidBy(() => RescueDialogEntries().Length)
        themed := T_SaidBy(() => (ApplyThemeToRescue(), "done"))
    }
}
class T_AskedList extends Array {
    ; Calls onLength once, when its length is read for the first time.
    onLength := ""
    Length {
        get {
            action := this.onLength
            this.onLength := ""
            if (action)
                action()
            return super.Length
        }
    }
}
T_AtTheNextFont(action) {
    ; The next SetFont() of any dialog runs action first. Returns what puts the old SetFont() back.
    own := Gui.Prototype.GetOwnPropDesc("SetFont"), setFont := own.Call
    Gui.Prototype.DefineProp("SetFont", { call: AskFirst })
    return () => Gui.Prototype.DefineProp("SetFont", own)

    AskFirst(dialog, args*) {
        ask := action, action := ""
        if (ask)
            ask()
        return setFont(dialog, args*)
    }
}
T_SaidBy(action) {
    ; What it returns, or the error it throws.
    try
        return action()
    catch as e
        return Type(e) ": " e.Message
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
        Check(RegExMatch(said, "Windows says: \S"), "Windows' reason in the message: <" said ">")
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
Test_FailedDownloadIsLogged() {
    global UpdateVersion := "9.9.9"
    said := ""
    ShowUpdateDialog()
    updateGui.installWanted := true
    SetTimer(AnswerMessage, 50)
    try {
        written := T_DiagLog(() => OnUpdateDownloaded({ status: "error", version: "", text: "No such host`r`nis known." }))
        Check(InStr(said, "The update could not be downloaded."), "message: <" said ">")
        Check(InStr(written, "UPDATE failed: The update could not be downloaded. No such host is known.`n"), "log: <" written ">")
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
Test_HelperThatDoesNotStartIsLogged() {
    ; No updater-helper.exe lies beside the tests; then one that is no program.
    answer := ""
    try {
        for command in ["check", "download"] {
            name := command
            said := T_DiagLog(() => answer := RunUpdateHelper(name, "", (*) => 0))
            Eq(answer, false, "answer without a helper, " command)
            Check(InStr(said, "UPDATE-" StrUpper(command) " failed: updater-helper.exe is not there`n"), "log without a helper, " command ": <" said ">")
        }
        FileAppend("no program", A_ScriptDir "\updater-helper.exe")
        said := T_DiagLog(() => answer := RunUpdateHelper("check", "", (*) => 0))
        Eq(answer, false, "answer with a helper that is no program")
        Check(RegExMatch(said, "UPDATE-CHECK failed: updater-helper\.exe did not start: (?!Failed attempt)\S"), "log with a helper that is no program: <" said ">")
    } finally {
        T_RemoveHelper()
    }
}
Test_InstallingGetsAnAnswerFile() {
    ; A copy of AutoHotkey in the place of updater-helper.exe runs the script "apply", which writes down the words behind it.
    out := T_SANDBOX "\words.txt", answerFile := APP_DATA_DIR "\update-apply.txt"
    FileCopy(A_AhkPath, A_ScriptDir "\updater-helper.exe", true)
    try FileDelete(A_ScriptDir "\apply")
    FileAppend('#NoTrayIcon`nwords := ""`nfor word in A_Args`n    words .= word "|"`nFileAppend(words, "' out '.tmp", "UTF-8")`nFileMove("' out '.tmp", "' out '")`n', A_ScriptDir "\apply", "UTF-8")
    try FileDelete(answerFile)
    FileAppend("error`n`nof an older try", answerFile, "UTF-8")
    try {
        StartInstalling()
        T_Wait(() => FileExist(out), "the helper was not started")
        Eq(FileExist(out) ? FileRead(out, "UTF-8") : "", ProcessExist() "|" answerFile "|", "words behind apply")
        Eq(FileExist(answerFile), "", "the answer of an older try")
    } finally {
        T_RemoveHelper()
        for path in [A_ScriptDir "\apply", answerFile]
            try FileDelete(path)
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
        for path in [old, fresh, other]
            FileAppend("ok`n9.9.9`nnotes", path, "UTF-8-RAW")
        for path in [old, other]
            FileSetTime(DateAdd(A_Now, -2, "Days"), path)
        DeleteOldAnswerFiles()
        Check(!FileExist(old), "an answer of two days ago is still there")
        Check(FileExist(fresh), "an answer of today was deleted")
        Check(FileExist(other), "a file that is no answer was deleted")
    } finally {
        for path in [old, fresh, other]
            try FileDelete(path)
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
    ; from here; a line in the log goes with it, and with the reason, when the helper has left one.
    folder := T_SANDBOX "\start\bilbospocketses\minimize-to-tray", logFile := folder "\tray-diag.log", answerFile := folder "\update-apply.txt"
    EnvSet("LOCALAPPDATA", T_SANDBOX "\start")
    EnvSet("MTT_TEST_OUT", T_SANDBOX "\suspended.txt")
    try {
        for row in [["", 0, ""], ["/updatefailed", 1, ""], ["/updatefailed", 1, "no downloaded`r`nrelease to apply"]] {
            args := row[1], expected := row[2]
            try FileDelete(logFile)
            if (row[3] != "") {
                DirCreate(folder)
                FileAppend("error`n`n" row[3], answerFile, "UTF-8-RAW")
            }
            T_RunToEnd(Format('"{1}" /ErrorStdOut "{2}\start.ahk" {3}', A_AhkPath, A_ScriptDir, args))
            said := FileExist(logFile) ? FileRead(logFile, "UTF-8") : ""
            Check(InStr(said, "==== DiagInit ===="), "test setup: no log of a start with '" args "'")
            Eq(InStr(said, "UPDATE failed: ") ? 1 : 0, expected, "failure reported by a start with '" args "'")
            if (expected)
                Check(InStr(said, "this is still version " APP_VERSION (row[3] == "" ? "" : ": no downloaded release to apply") "`n"), "reason '" row[3] "' in the log: <" said ">")
            Eq(FileExist(answerFile), "", "the answer file after a start with '" args "'")
        }
    } finally {
        EnvSet("LOCALAPPDATA", T_SANDBOX)
    }
}
Test_RuntimeOfTheHelperIsReadByWindowsPowerShell() {
    ; check-notices.ps1 as a person starts it, with the PowerShell 5.1 that every Windows has. The suite has
    ; no built updater-helper.exe, so it makes a file with the parts of one that the script reads.
    helper := T_SANDBOX "\runtime-of.exe", out := T_SANDBOX "\runtime-of.txt"
    ; PSModulePath: when PowerShell 7 started the suite, it names folders that are not for 5.1.
    cmd := Format('{1} /c "(set "PSModulePath=" & "{2}\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass'
        . ' -File "{3}\..\check-notices.ps1" -RuntimeOf "{4}" && echo exit 0 || echo another exit) > "{5}" 2>&1"', A_ComSpec, A_WinDir, A_ScriptDir, helper, out)
    try {
        T_WriteHelperFile(helper, "99.1.2")
        T_RunToEnd(cmd, "Hide")
        Eq(Trim(RegExReplace(FileRead(out), "\s+", " ")), "99.1.2 exit 0", "what check-notices.ps1 -RuntimeOf says")
    } finally {
        for path in [helper, out]
            try FileDelete(path)
    }
}
T_WriteHelperFile(path, version) {
    ; A .NET program in one file names its header by its place, right before a fixed mark. The header has 12 bytes
    ; of numbers, a name with its length before it, and the place and length of two texts: libraries and settings.
    static MARK := "8b1202b96a612038727b930214d7a03213f5b9e6efae3318ee3b2dce24b36aae", HEADER := 40, PLACES := 57, TEXTS := 89
    libraries := '{"libraries":{"updater-helper/1.0.0":{}}}'
    settings := '{"runtimeOptions":{"includedFrameworks":[{"name":"Microsoft.NETCore.App","version":"' version '"}]}}'
    fileBytes := Buffer(TEXTS + StrLen(libraries) + StrLen(settings) + 1, 0)
    NumPut("Int64", HEADER, fileBytes)
    Loop StrLen(MARK) // 2
        NumPut("UChar", Integer("0x" SubStr(MARK, A_Index * 2 - 1, 2)), fileBytes, 7 + A_Index)
    NumPut("UChar", 4, fileBytes, HEADER + 12)
    StrPut("test", fileBytes.Ptr + HEADER + 13, "UTF-8")
    NumPut("Int64", TEXTS, "Int64", StrLen(libraries), "Int64", TEXTS + StrLen(libraries), "Int64", StrLen(settings), fileBytes, PLACES)
    StrPut(libraries, fileBytes.Ptr + TEXTS, "UTF-8")        ; each ends with a zero byte, which the next one covers
    StrPut(settings, fileBytes.Ptr + TEXTS + StrLen(libraries), "UTF-8")
    written := FileOpen(path, "w", "UTF-8-RAW")
    written.RawWrite(fileBytes)
    written.Close()
}
