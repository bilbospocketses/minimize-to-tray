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
SetWinDelay(-1)

global mode  := A_Args[1]
global wins  := Map()
global armed := false
baseX := Integer(A_Args[2]), baseY := Integer(A_Args[3])

if (mode = "nohide" || mode = "noshow")
    OnMessage(0x0046, OnPosChanging)     ; WM_WINDOWPOSCHANGING
if (mode = "closeothers")
    OnMessage(0x0018, OnShowWindow)      ; WM_SHOWWINDOW

Loop A_Args.Length - 3 {
    title := A_Args[A_Index + 3]
    x := baseX + (A_Index - 1) * 40, y := baseY + (A_Index - 1) * 40
    if (mode = "shell") {
        wins[MakeShellWindow(title, x, y)] := 0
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

MakeShellWindow(title, x, y) {
    static atom := 0, clsName := "WorkerW"
    hInst := DllCall("GetModuleHandleW", "Ptr", 0, "Ptr")
    if (!atom) {
        user32 := DllCall("GetModuleHandleW", "Str", "user32", "Ptr")
        wc := Buffer(80, 0)              ; WNDCLASSEXW (x64)
        NumPut("UInt", 80, wc, 0)
        NumPut("Ptr", DllCall("GetProcAddress", "Ptr", user32, "AStr", "DefWindowProcW", "Ptr"), wc, 8)
        NumPut("Ptr", hInst, wc, 24)
        NumPut("Ptr", StrPtr(clsName), wc, 64)
        atom := DllCall("RegisterClassExW", "Ptr", wc, "UShort")
    }
    return DllCall("CreateWindowExW", "UInt", 0, "Str", clsName, "Str", title, "UInt", 0x10CF0000
        , "Int", x, "Int", y, "Int", 300, "Int", 200, "Ptr", 0, "Ptr", 0, "Ptr", hInst, "Ptr", 0, "Ptr")
}
