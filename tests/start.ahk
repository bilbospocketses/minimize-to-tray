#Requires AutoHotkey v2.0
#Warn All, StdOut
; Test helper: starts the app as run-tests.ahk asks and exits as soon as the start is done. Writes
; A_IsSuspended at the exit to the file named by MTT_TEST_OUT.
OnExit((*) => FileAppend(A_IsSuspended, EnvGet("MTT_TEST_OUT")))

#Include ..\minimize-to-tray.ahk

ExitApp
