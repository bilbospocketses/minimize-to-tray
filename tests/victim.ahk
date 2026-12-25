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
;   island, frame, frame32, scaffold, nested, inside
;               windows that answer the question for the title bar as real programs do (see hitTests)
;   hang        freezes on message 0x8001, for 15 s or until the event "mtt-test-wake-<pid>" is set. The
;               window's property "mtt-test-frozen" is 1 while it is frozen and 2 after that
;   click       no windows:clicks the middle mouse button <x> times where the cursor is, and exits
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
    "inside",   { cls: "mtt-hit-test", top: 1, inner: 2 })
global hitAnswers := Map()      ; window -> its answer

if (mode = "click") {
    Loop baseX {
        DllCall("mouse_event", "UInt", 0x20, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0)     ; MOUSEEVENTF_MIDDLEDOWN
        DllCall("mouse_event", "UInt", 0x40, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0)     ; MOUSEEVENTF_MIDDLEUP
    }
    ExitApp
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
    DllCall("WaitForSingleObject", "Ptr", wakeEvent, "UInt", 15000)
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
        child := NewWindow(kind.cls, "", 0x50000000, half, 0, half, h, top)     ; WS_CHILD | WS_VISIBLE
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
    if (msg = 0x0084 && hitAnswers.Has(hwnd))       ; WM_NCHITTEST
        return hitAnswers[hwnd]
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
