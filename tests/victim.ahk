#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
; Test helper: a separate process that owns the windows run-tests.ahk hides and restores.
;
;   victim.ahk <mode> <x> <y> <title> [<title> ...]
;
; Modes:
;   plain       ordinary windows
;   nohide      refuses to be hidden (stands in for a window mtt may not touch, e.g. elevated)
;   noshow      can be hidden but refuses to be shown again
;   closeothers showing any window again closes all the others in this process
;   shell       windows of class WorkerW, like the desktop's
;   island, frame, frame32, scaffold, nested, inside, document, ghost, popup, store
;               windows that answer the question for the title bar as real programs do (see hitTests).
;               The window's properties "mtt-test-down" and "mtt-test-up" count the middle clicks on
;               a title bar that reach the program. With the property "mtt-test-from" on its window such a
;               program is slow to answer once: it sends the question for a hand-over in the name of that
;               window to the one in "mtt-test-main", and answers 200 ms later
;   slow        takes 0.6 s for each answer to WM_NULL. The window's property "mtt-test-answers" counts them
;   hang        freezes on message 0x8001, for a minute or until the event "mtt-test-wake-<pid>" is set.
;               The window's property "mtt-test-frozen" is 1 while it is frozen and 2 after that
;   click       no windows: clicks the middle mouse button <x> times where the cursor is, and exits. With
;               1 for <y> it first waits for the event "mtt-test-click", and the file named by <title>
;               gets three lines of times in ms: waits of 200 ms, the clicks, waits of 200 ms again
;   closing     no windows to hide: creates a hidden window and closes it, every <x> ms and <y> times, and
;               exits. The window whose handle is <title> counts them in its property "mtt-test-closed"
;   copy        plays another running copy of the app, the one whose path is <title>: its main window and its
;               stub window. It does nothing by itself but close when it is asked to; the stub window's
;               properties "mtt-test-HandOver.v1" and "mtt-test-Done.v1" hold who sent that message last,
;               "mtt-test-messages" how many came
SetWinDelay(-1)

global mode  := A_Args[1]
global wins  := Map()
global armed := false
baseX := Integer(A_Args[2]), baseY := Integer(A_Args[3])

; What the parts of a window say to WM_NCHITTEST: 1 = inside, 2 = title bar, 0xFFFFFFFF = the
; "transparent, ask my parent" (-1) of a 32-bit program. The child covers the right half of the
; client area, onTop covers the child, and the left half has no child. inner is a window put
; inside without being marked as a child.
global hitTests := Map(
    "island",   { cls: "CASCADIA_HOSTING_WINDOW_CLASS", top: 2, child: 2 },     ; Windows Terminal
    "frame",    { cls: "mtt-hit-test", top: 2, child: 1 },                      ; Settings
    "frame32",  { cls: "mtt-hit-test", top: 2, child: 0xFFFFFFFF },
    "scaffold", { cls: "mtt-hit-test", top: 1, child: 2 },                      ; File Explorer
    "nested",   { cls: "mtt-hit-test", top: 1, child: 2, onTop: 0xFFFFFFFF },
    "inside",   { cls: "mtt-hit-test", top: 1, inner: 2 },
    "document", { cls: "mtt-hit-test", top: 1, child: 2, childStyle: 0x00C00000 },     ; WS_CAPTION: several documents in one window
    "popup",    { cls: "Xaml_WindowedPopupClass", top: 1 },      ; a menu or a tooltip in a window of its own
    "slow",     { cls: "mtt-hit-test", top: 2 },
    "store",    { cls: "ApplicationFrameWindow", top: 2 },      ; the frame of a Store app, with no app inside
    "ghost",    { cls: "Ghost", top: 2 })       ; a program's own window with the class name of Windows' stand-in for a frozen one
global hitAnswers := Map()      ; window -> its answer

if (mode = "click") {
    if (baseY) {
        go := DllCall("CreateEventW", "Ptr", 0, "Int", 1, "Int", 0, "Str", "mtt-test-click", "Ptr")
        FileAppend(TimesOf(6, Wait200) "`n", A_Args[4])
        DllCall("WaitForSingleObject", "Ptr", go, "UInt", 60000)
    }
    times := TimesOf(baseX, MiddleClick)
    if (baseY)
        FileAppend(times "`n" TimesOf(6, Wait200) "`n", A_Args[4])
    ExitApp
}
if (mode = "closing") {
    Loop baseY {
        DllCall("Sleep", "UInt", baseX)
        DllCall("DestroyWindow", "Ptr", NewWindow("Static", "", 0, 0, 0, 10, 10))
        DllCall("SetPropW", "Ptr", Integer(A_Args[4]), "Str", "mtt-test-closed", "Ptr", A_Index)
    }
    ExitApp
}
if (mode = "copy") {
    DetectHiddenWindows(true)
    WinSetTitle(A_Args[4], "ahk_id " A_ScriptHwnd)
    global stub := Gui(, "minimize-to-tray-stub")
    for name in ["HandOver.v1", "Done.v1"]
        OnMessage(DllCall("RegisterWindowMessageW", "Str", "minimize-to-tray." name, "UInt"), NoteSender.Bind(name))
    DllCall("SetPropW", "Ptr", stub.Hwnd, "Str", "mtt-test-ready", "Ptr", 1)
    Persistent()
    return
}
if (mode = "nohide" || mode = "noshow")
    OnMessage(0x0046, OnPosChanging)     ; WM_WINDOWPOSCHANGING
if (mode = "closeothers")
    OnMessage(0x0018, OnShowWindow)      ; WM_SHOWWINDOW
if (mode = "hang") {
    global wakeEvent := DllCall("CreateEventW", "Ptr", 0, "Int", 0, "Int", 0, "Str", "mtt-test-wake-" ProcessExist(), "Ptr")
    OnMessage(0x8001, OnFreeze)
}

Loop A_Args.Length - 3 {
    title := A_Args[A_Index + 3]
    x := baseX + (A_Index - 1) * 40, y := baseY + (A_Index - 1) * 40
    if (mode = "shell") {
        wins[MakeShellWindow(title, x, y)] := 0
    } else if (hitTests.Has(mode)) {
        wins[MakeHitTestWindow(title, x, y)] := 0
    } else {
        g := Gui("+Resize", title)
        g.OnEvent("Close", (guiObj, *) => guiObj.Destroy())
        g.Show(Format("x{1} y{2} w300 h200", x, y))
        wins[g.Hwnd] := g
    }
}
armed := true
Persistent()

TimesOf(times, action) {
    list := ""
    Loop times {
        start := A_TickCount
        action()
        list .= (A_Index > 1 ? " " : "") . (A_TickCount - start)
    }
    return list
}

MiddleClick() {
    DllCall("mouse_event", "UInt", 0x20, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0)     ; MOUSEEVENTF_MIDDLEDOWN
    DllCall("mouse_event", "UInt", 0x40, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0)     ; MOUSEEVENTF_MIDDLEUP
}

Wait200() => DllCall("Sleep", "UInt", 200)

NoteSender(name, from, *) {
    DllCall("SetPropW", "Ptr", stub.Hwnd, "Str", "mtt-test-messages", "Ptr", DllCall("GetPropW", "Ptr", stub.Hwnd, "Str", "mtt-test-messages", "Ptr") + 1)
    DllCall("SetPropW", "Ptr", stub.Hwnd, "Str", "mtt-test-" name, "Ptr", from)
    return 0
}

OnPosChanging(wParam, lParam, msg, hwnd) {
    if (!armed || !wins.Has(hwnd))
        return
    ; WINDOWPOS.flags is at offset 32 on x64. 0x80 = SWP_HIDEWINDOW, 0x40 = SWP_SHOWWINDOW.
    flags := NumGet(lParam, 32, "UInt")
    NumPut("UInt", flags & ~(mode = "nohide" ? 0x80 : 0x40), lParam, 32)
}

OnShowWindow(wParam, lParam, msg, hwnd) {
    if (!armed || !wParam || !wins.Has(hwnd))
        return
    for other, g in wins.Clone() {
        if (other != hwnd) {
            wins.Delete(other)
            g.Destroy()
        }
    }
}

OnFreeze(wParam, lParam, msg, hwnd) {
    DllCall("SetPropW", "Ptr", hwnd, "Str", "mtt-test-frozen", "Ptr", 1)
    DllCall("WaitForSingleObject", "Ptr", wakeEvent, "UInt", 60000)
    DllCall("SetPropW", "Ptr", hwnd, "Str", "mtt-test-frozen", "Ptr", 2)
    return 0
}

MakeShellWindow(title, x, y) {
    static atom := 0
    if (!atom) {
        user32 := DllCall("GetModuleHandleW", "Str", "user32", "Ptr")
        atom := RegisterWindowClass("WorkerW", DllCall("GetProcAddress", "Ptr", user32, "AStr", "DefWindowProcW", "Ptr"))
    }
    return NewWindow("WorkerW", title, 0x10CF0000, x, y, 300, 200)   ; WS_VISIBLE | WS_OVERLAPPEDWINDOW
}

MakeHitTestWindow(title, x, y) {
    static atom := 0
    kind := hitTests[mode]
    if (!atom)
        atom := RegisterWindowClass(kind.cls, CallbackCreate(AnswerHitTest, "F", 4))
    top := NewWindow(kind.cls, title, 0x00CF0000, x, y, 300, 200)    ; shown last, when it is complete
    area := Buffer(16, 0)
    DllCall("GetClientRect", "Ptr", top, "Ptr", area)
    half := NumGet(area, 8, "Int") // 2, h := NumGet(area, 12, "Int")
    hitAnswers[top] := kind.top
    if (kind.HasProp("child")) {
        style := 0x50000000 | (kind.HasProp("childStyle") ? kind.childStyle : 0)    ; WS_CHILD | WS_VISIBLE
        child := NewWindow(kind.cls, "", style, half, 0, half, h, top)
        hitAnswers[child] := kind.child
        if (kind.HasProp("onTop"))
            hitAnswers[NewWindow(kind.cls, "", 0x50000000, 0, 0, half, h, child)] := kind.onTop
    }
    if (kind.HasProp("inner")) {
        inner := NewWindow(kind.cls, "", 0x80000000, 40, 60, 150, 100)  ; WS_POPUP
        DllCall("SetParent", "Ptr", inner, "Ptr", top)
        DllCall("ShowWindow", "Ptr", inner, "Int", 8)   ; SW_SHOWNA
        hitAnswers[inner] := kind.inner
    }
    DllCall("ShowWindow", "Ptr", top, "Int", 5)     ; SW_SHOW
    return top
}

AnswerHitTest(hwnd, msg, wParam, lParam) {
    msg &= 0xFFFFFFFF       ; the upper half of the slot is undefined
    if (msg = 0 && (from := DllCall("RemovePropW", "Ptr", hwnd, "Str", "mtt-test-from", "Ptr"))) {     ; WM_NULL
        DllCall("PostMessageW", "Ptr", DllCall("GetPropW", "Ptr", hwnd, "Str", "mtt-test-main", "Ptr")
            , "UInt", DllCall("RegisterWindowMessageW", "Str", "minimize-to-tray.HandOver.v1", "UInt"), "Ptr", from, "Ptr", 0)
        DllCall("Sleep", "UInt", 200)
    }
    if (msg = 0x0084 && hitAnswers.Has(hwnd))       ; WM_NCHITTEST
        return hitAnswers[hwnd]
    if (msg = 0 && mode = "slow") {         ; WM_NULL
        DllCall("Sleep", "UInt", 600)
        DllCall("SetPropW", "Ptr", hwnd, "Str", "mtt-test-answers", "Ptr", DllCall("GetPropW", "Ptr", hwnd, "Str", "mtt-test-answers", "Ptr") + 1)
    }
    if (msg = 0x00A7 || msg = 0x00A8) {     ; WM_NCMBUTTONDOWN, WM_NCMBUTTONUP
        top := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr"), name := (msg = 0x00A7) ? "mtt-test-down" : "mtt-test-up"
        DllCall("SetPropW", "Ptr", top, "Str", name, "Ptr", DllCall("GetPropW", "Ptr", top, "Str", name, "Ptr") + 1)
    }
    return DllCall("DefWindowProcW", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

RegisterWindowClass(clsName, windowProc) {
    wc := Buffer(80, 0)              ; WNDCLASSEXW (x64)
    NumPut("UInt", 80, wc, 0)
    NumPut("Ptr", windowProc, wc, 8)
    NumPut("Ptr", DllCall("GetModuleHandleW", "Ptr", 0, "Ptr"), wc, 24)
    NumPut("Ptr", StrPtr(clsName), wc, 64)
    return DllCall("RegisterClassExW", "Ptr", wc, "UShort")
}

NewWindow(clsName, title, style, x, y, w, h, parent := 0) {
    return DllCall("CreateWindowExW", "UInt", 0, "Str", clsName, "Str", title, "UInt", style
        , "Int", x, "Int", y, "Int", w, "Int", h, "Ptr", parent, "Ptr", 0
        , "Ptr", DllCall("GetModuleHandleW", "Ptr", 0, "Ptr"), "Ptr", 0, "Ptr")
}
