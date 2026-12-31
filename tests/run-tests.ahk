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

; Run elevated while the person's Run as Administrator is on, the app would take the person's real list of hidden windows, and the rows would
; empty it. Then the suite says so on its standard output and ends with 99, before it touches a file or a key.
if ((T_Reason := T_Refusal()) != "") {
    try FileOpen("*", "w").WriteLine(T_Reason)
    ExitApp(99)
}
global T_RESULTS := A_Args.Length ? A_Args[1] : A_ScriptDir "\results.txt"
global T_SANDBOX := A_Temp "\mtt-tests-" ProcessExist()
global T_VICTIM  := A_ScriptDir "\victim.ahk"
global T_Checks := 0, T_Problems := [], T_Pids := [], T_KeysDown := [], T_HoldTimer := 0, T_MarkKey := "", T_NotInFront := false
global T_Exits := -1        ; how often the app wanted to end since a row set this to 0; -1 = it may
global T_ExitCode := 0, T_AtExit := 0       ; with which code, and what a row wants to look at in that moment
global T_FirstUid := 1      ; the first number this row's tray icons can have
global VK_SHIFT := 0x10, VK_CONTROL := 0x11, VK_ALT := 0x12, VK_ESCAPE := 0x1B, VK_Z := 0x5A, VK_LWIN := 0x5B, VK_F24 := 0x87
try FileDelete(T_RESULTS)
DirCreate(T_SANDBOX)
T_SANDBOX := RealPath(T_SANDBOX)     ; TEMP can be a short name, which the reading rule does not take for the same path
EnvSet("LOCALAPPDATA", T_SANDBOX)
OnError(T_OnError)

#Include ..\minimize-to-tray.ahk

T_RunAll()

T_Refusal(elevated := A_IsAdmin, askRoot := T_PersonsRoot) {
    ; Why the suite must not run here, or "". A setting that Windows does not let it read can be on.
    if (!elevated || (root := askRoot()) == "")
        return ""
    try isOn := RegRead(root "\Software\bilbospocketses\minimize-to-tray", "RunAsAdmin") = 1
    catch OSError as e
        isOn := (e.Number != 2)     ; ERROR_FILE_NOT_FOUND: it was never set
    return isOn ? "The suite does not run elevated while Run as Administrator is on: it would use your real list of hidden windows. Turn it off, or run the suite with normal rights." : ""
}
T_PersonsRoot() => (sid := FindPerson().sid) == "" ? "" : "HKEY_USERS\" sid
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
        Test_LoginTaskOfAnotherAccountIsLeftAlone,
        Test_OwnLoginTaskWithoutAProgramGoesAtTheUninstall,
        Test_LoginTaskWithoutAProgramOfAnotherAccountStays,
        Test_LoginTaskNamesTheAccountOfTheUser,
        Test_UnreadableDateDoesNotStopTheStart,
        Test_TimeOfAHideIgnoresTheUsersCalendar,
        Test_TimesInTheLogsIgnoreTheUsersCalendar,
        Test_LogDoesNotNameTheAccount,
        Test_RescueLogDoesNotNameTheAccount,
        Test_LineBreakBehindTheFolderHidesTheNameToo,
        Test_TimeOfTheDiagnosticIgnoresTheUsersCalendar,
        Test_UninstallKeepsTheListWhileAWindowStaysHidden,
        Test_WindowIsMarkedBeforeItIsHidden,
        Test_MarkGoesWhenTheWindowIsShown,
        Test_RefusedHideLeavesNoMark,
        Test_WindowThatStaysHiddenKeepsItsMark,
        Test_MarkGoesWhenTheProgramShowedItsWindow,
        Test_MarkedRecordCountsOnlyWithTheMark,
        Test_WordInARecordSurvivesARewrite,
        Test_WindowKnownOnlyByItsMarkIsOffered,
        Test_WindowOfAnotherRunningCopyIsLeftToIt,
        Test_WindowTakenMeanwhileIsNotRestored,
        Test_WindowTakenMeanwhileDoesNotGoToThisTray,
        Test_WindowTakenMeanwhileIsNotShownByTheExit,
        Test_WindowThatNobodyTookIsHandledAsBefore,
        Test_NextHideKeepsWhatAnotherCopyWrote,
        Test_LeaveHiddenKeepsWhatAnotherCopyWrote,
        Test_NextHideKeepsAnotherCopysMark,
        Test_RecordOfACopyThatIsGoneIsReplaced,
        Test_OpenDialogChangesNoRecordOfOneCopy,
        Test_LeftOverMarksGoOnceTheRecordIsSaved,
        Test_SettingOffLeavesNoTrace,
        Test_TurningTheSettingOnMarksTheTray,
        Test_PersonOfTheSameNameIsNotLookedUp,
        Test_OtherPersonIsLookedUp,
        Test_RealQuestionsNameThisAccount,
        Test_WhoseSettingsAndFolder,
        Test_ProtectedCopyIsKnownByItsPath,
        Test_SettingsAreReadWhereTheAnswerSays,
        Test_SettingThatCannotBeReadIsNotOff,
        Test_OnePlaceKnowsTheUsersRegistry,
        Test_PersonsFolderIsTheOneWindowsNames,
        Test_SettingOfAnotherAccountMakesNoMarks,
        Test_SettingIsTurnedOnForThePerson,
        Test_SettingStaysOffWithoutThePerson,
        Test_TextsAboutTheAdministratorCopy,
        Test_RightsOfTheProtectedCopy,
        Test_FolderGetsExactlyItsRights,
        Test_NormalRightsMakeNoProtectedCopy,
        Test_LinkInPlaceOfAProtectedFolderIsRefused,
        Test_ProtectedCopyIsWritten,
        Test_ProtectedCopyIsReplacedWhileItRuns,
        Test_OldProtectedCopyComesBack,
        Test_ProtectedCopyIsMineOrNot,
        Test_LeftOverFilesAreDeleted,
        Test_ProtectedCopyIsRemoved,
        Test_RemovalLeavesOtherFilesAlone,
        Test_RemovalTakesOnlyASid,
        Test_RemovalNeverTouchesALaterCopy,
        Test_RemovalGoesOnWhenTheNextCopyFails,
        Test_LastChoiceOfSeveralCounts,
        Test_CopyThatIsToGoIsNotMine,
        Test_SettingThatIsOnAgainStopsTheRemoval,
        Test_TaskForTheNextLogonNeedsItsFile,
        Test_ErrorNumberIsNeverZero,
        Test_NormalCopyHandsItsWindowsOver,
        Test_ProtectedCopyTakesTheWindowsOver,
        Test_ProtectedCopyKeepsWhatANormalOneCannotShow,
        Test_NormalCopyLeavesWhatTheProtectedOneKeeps,
        Test_MarksStayUntilTheListIsWritten,
        Test_OldCopyIsWholeAgainWhenTheNewOneEnds,
        Test_OldCopyThatIsClosedMeanwhile,
        Test_WindowOnItsWayToTheTrayIsShownAgain,
        Test_NewCopyAsksOnlyTheRightOnes,
        Test_OnlyTheRightCopyGetsAnAnswer,
        Test_StartsWaitForEachOther,
        Test_RestCopyDoesNothingElse,
        Test_RestCopySeesTheSettingGoOff,
        Test_RestCopyGoesToTheNextProtectedCopy,
        Test_ExitTellsTheRestCopyWhatToDo,
        Test_FolderGoesWithTheProtectedCopy,
        Test_RemovalTaskSaysExactlyThis,
        Test_TaskThatIsNotThereIsNoError,
        Test_SettingOffAsksNobody,
        Test_StartTable,
        Test_NoStartIsEndless,
        Test_ProtectedCopyLooksAtTheTableTwice,
        Test_WhoIsGuarded,
        Test_WaitingCopyIsKnownByItsProgram,
        Test_AnswerToTheQuestionForRights,
        Test_StartEndsOrGoesOnByTheAnswer,
        Test_StartOfTheOwnFileLetsWindowsShowBoxes,
        Test_ExitCodeOfTheOwnFileIsTheProgramsOwn,
        Test_MessagesAreAnsweredWhileTheOwnFileRuns,
        Test_UnknownEndOfTheOwnFileIsAFailure,
        Test_HandleOfTheOwnFileIsClosedOnce,
        Test_NumberOfTheFailureIsNotLost,
        Test_NoAtABoxOfWindowsIsSilent,
        Test_RefusedStartOfTheOwnFileIsTold,
        Test_OwnFileThatIsNotThereIsNotStarted,
        Test_OwnFileInAFolderThatIsNotThereIsNotStarted,
        Test_AnyOtherLookLeavesTheOwnFileToWindows,
        Test_OwnFileThatIsNotThereIsTold,
        Test_OnlyTheOwnFileMayBringBoxesOfWindows,
        Test_FailedStepSaysSoToSomebody,
        Test_FirstLinesUseWindowsOwnValues,
        Test_SourceOfAProtectedCopy,
        Test_SettingOfAnUninstalledApp,
        Test_QuestionAboutTheSourceComesOnce,
        Test_ProtectedCopyWithTheSettingOffStartsTheSource,
        Test_OtherCopiesOfAProtectedOne,
        Test_SourceOnAShareIsFound,
        Test_ProtectedCopyWithoutRightsPassesOn,
        Test_TaskOfANormalStartSaysExactlyThis,
        Test_NormalStartLeavesNoTask,
        Test_TextsAboutTheSource,
        Test_OnlyTheCopyThatMakesTheProtectedOneLeavesLockAndList,
        Test_QuestionClosesWhenAnotherCopyTakesOver,
        Test_HideThatIsSlowGivesWayToAnotherCopy,
        Test_HiddenWindowStaysWithTheCopyThatTookIt,
        Test_WindowWithoutAMarkKeepsItsRecord,
        Test_OfferedWindowsHaveTheMark,
        Test_RestCopyAnswersNobodyWithLessRights,
        Test_DoneOfACopyThatIsGoneIsNotTaken,
        Test_ForeignWindowWithTheSameHandleIsLeftAlone,
        Test_NoMarkNoHideWithoutAList,
        Test_FolderStaysForTheNextProtectedCopy,
        Test_OnlyThePersonsOwnFileIsRead,
        Test_ListBehindALinkIsNotThere,
        Test_ListIsReadWhileItIsReplaced,
        Test_GuardedCopyWritesNothingOfThePersons,
        Test_WayToAFileIsHeld,
        Test_IconsOfAGuardedCopy,
        Test_FrameWhoseProgramIsUnknownIsHidden,
        Test_TurningOnGoesOnWithTheWindows,
        Test_NoAndFailureGiveEverythingBack,
        Test_ElevatedCopyPreparesItselfAndGoesBack,
        Test_TurningOnInsideAProtectedCopy,
        Test_DownloadUnderWayDoesNotStartTheHelperElevated,
        Test_RemovalTaskThatComesBackKeepsTheSettingOff,
        Test_NoDuringAHandOverTakesNothingBack,
        Test_NoLeavesTheNumberWhileTheMarksStand,
        Test_NothingInterruptsTheDebugPrivilege,
        Test_NoLinkIsFollowedToAProgram,
        Test_MovedProgramMakesItsCopyAnew,
        Test_LoginTaskOfACopyOpenedThroughALinkIsLowered,
        Test_ElevatedCopyFollowsNoLinkToItsPartner,
        Test_LoginTaskTable,
        Test_LoginTaskOfTheProtectedCopySaysExactlyThis,
        Test_LoginTaskOfANormalCopyIsTheSameAsBefore,
        Test_LoginTaskThatWindowsDoesNotTellOfIsNotNone,
        Test_LoginTaskIsThePersonsByNameOrSid,
        Test_LoginTaskIsMadeAgainWhenAnotherOneComesBetween,
        Test_LoginTaskWhenTheSettingIsChangedInANormalCopy,
        Test_FailedTurningOnShowsWhatWindowsHas,
        Test_NoteWhenRunOnLoginStaysOn,
        Test_UninstallCountsThePersonsProtectedCopy,
        Test_UninstallLetsTheProtectedCopyGo,
        Test_UninstallWithoutAProtectedCopyIsAsBefore,
        Test_UninstallWaitsForTheProtectedCopyThatRuns,
        Test_UninstallShowsWindowsThatOnlyTheirMarkTellsOf,
        Test_MessageOfTheUninstallClosesByItself,
        Test_UninstallAsksAboutTheTaskThatStays,
        Test_UninstallAsksNothingWithoutNeed,
        Test_TaskIsAskedAboutOnce,
        Test_BoxAboutTheTaskClosesByItself,
        Test_TaskThatIsAnotherCopysAfterAYesIsNotDeleted,
        Test_TaskThatIsAnotherCopysAfterANoIsNotMentioned,
        Test_TextsAboutTheTask,
        Test_UninstallTakesThePicturesAway,
        Test_ProtectedCopyDoesNothingForTheInstaller,
        Test_HookGoesOnOnlyWithWindowsOwnEnvironment,
        Test_ReadmeNamesWhatTheAppUses,
        Test_LastStartAfterTheUninstallShowsTheWindows,
        Test_StartWithTheSettingOffLeavesTheWindowsHidden,
        Test_ProtectedCopyOfAnUnknownProgramIsAnothers,
        Test_LoginTaskSurvivesASourceThatCannotBeRead,
        Test_LoginTaskThatIsLostIsMadeAgain,
        Test_RetryLeavesTheTaskOfAnotherPerson,
        Test_RestCopyTellsOnceThatTheLoginTaskIsLost,
        Test_SettingThatCannotBeReadIsNotOn,
        Test_WindowInTwoTraysStaysWithItsMark,
        Test_WindowThatLostItsMarkInTheTrayIsOffered,
        Test_AnotherAccountsCopyLeavesThePersonsMarks,
        Test_TurningOnMarksWhatTheDialogOffers,
        Test_RecordOfAnOfferedWindowGoesWithItsNewMark,
        Test_StartForgetsWindowsThatClosedMeanwhile,
        Test_StaleOfferGetsNoMark,
        Test_StaleOfferIsNotRestored,
        Test_StaleOfferDoesNotGoToTheTray,
        Test_StaleOfferIsNotShownByTheExit,
        Test_OffInAnotherCopyEndsTheTries,
        Test_ListOfAnotherAccountIsOnlyRead,
        Test_SettingThatWasNotWrittenIsOffAgain,
        Test_TurningOnFindsThePerson,
        Test_FolderMattersOnlyToACopyThatUsesIt,
        Test_SuiteStaysAwayFromRealWindows,
        Test_NewFileIsReadBackAndTriedFiveTimes,
        Test_FailedFirstMakingLeavesNothing,
        Test_ProtectedCopyLooksAfterTheLoginTask,
        Test_ProtectedCopySaysThatItsLoginTaskIsRefused,
        Test_MakingTheCopyComesBeforeItsLoginTask,
        Test_TextsAboutTurningOff,
        Test_TurningOffInAProtectedCopyGoesOn,
        Test_NormalCopyLetsTheProtectedOneGo,
        Test_ProtectedCopySeesItsSettingChange,
        Test_EndOfANormalStartIsAwaited,
        Test_SecondClickStartsNothing,
        Test_UpdateHelperOfAProtectedCopy,
        Test_InstallingFromAProtectedCopy,
        Test_VersionOfAnotherFormIsNoAnswer,
        Test_AddressOpensWithNormalRights,
        Test_LeftOverOneShotTasksAreDeleted,
        Test_NextProtectedCopyWaitsForTheOneThatStarts,
        Test_StartKeepsItsLockUntilItCanBeSeen,
        Test_CopyThatIsEndingDoesNotCount,
        Test_OnlyTheLastOneLeaves,
        Test_SourceIsStartedByOneOfTwo,
        Test_BothLocksOrNone,
        Test_NoClickIsAwaitedWithALock,
        Test_EndBeforeTheStubWindow,
        Test_ResultsOfAStart,
        Test_DeletionThatFailsIsLogged,
        Test_WindowsOfAProgramThatOnlySaysSoAreOffered,
        Test_HotkeysWaitForTheStartToFinish,
        Test_StartOffersAWindowThatWasLeftHidden,
        Test_GlobalsHaveTheirFirstValueBeforeTheStart,
        Test_RestoreDuringHideDoesNotLoseTheWindow,
        Test_ExitWritesTheStateFileOnce,
        Test_MissingGroupIconIsAddedAgain,
        Test_OwnIconIsNotRepairedWhileItIsElsewhere,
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
        Test_NoUpdateCheckOnWindows10,
        Test_FailedUpdateCheckIsLogged,
        Test_UpdateThatCouldNotBeInstalledIsReported,
        Test_RuntimeOfTheHelperIsReadByWindowsPowerShell,
    ]
    ; The app's own timers would run in the middle of a test.
    for timer in [DiagDiscoverAndStart, CheckForUpdateAsync, CheckUpdatesPeriodically]
        SetTimer(timer, 0)
    global SCHED_TASK_NAME := "minimize-to-tray-test"      ; no row touches the real login task
    OnExit(T_DeleteFolder)      ; after the app's Cleanup(), which saves its list and so makes the folder again
    OnExit(T_CatchExit, -1)     ; before it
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
    ExitApp(failed)
}

; ---- helpers -----------------------------------------------------------------
T_Log(line) {
    FileAppend(line "`n", T_RESULTS, "UTF-8-RAW")
}
T_DeleteFolder(*) {
    Loop 20 {       ; a virus scanner can hold a file for a moment
        try DirDelete(T_SANDBOX, true)
        if (!DirExist(T_SANDBOX))
            return 0
        Sleep(50)
    }
    try T_Log("NOTE the suite's own folder could not be deleted: " T_SANDBOX)
    return 0        ; anything else would stop the exit
}
T_CatchExit(reason, code) {
    ; Some rows let the app end, in a thread of its own: ExitApp ends the thread it is called in.
    global T_Exits, T_ExitCode
    if (T_Exits < 0)
        return 0
    T_Exits++, T_ExitCode := code
    if (T_AtExit)
        T_AtExit.Call()
    return 1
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
    global T_FirstUid := nextTrayUid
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
    T_SettingIsOff()
    T_PlayNobody()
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
    global T_NotInFront := false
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
    if (!came && T_NotInFront)
        what .= "; in front: " T_Front()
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
    ; make room for it, but closes on Esc. Other windows stay, such as a notification that nobody has
    ; closed: Windows can refuse the front to a program that got no key and no click, however often
    ; it asks. So after a second this clicks on the window, as a person would. Never while a test
    ; holds keys: Esc and a click with those are something else.
    static asked := 0, since := 0
    global T_NotInFront
    if (!WinActive(hwnd))
        WinActivate(hwnd)
    if (WinActive(hwnd)) {
        asked := 0, T_NotInFront := false
        return true
    }
    T_NotInFront := true        ; T_Wait() then says what is in front instead
    if (asked != hwnd) {
        asked := hwnd, since := A_TickCount
    } else if (A_TickCount - since > 1000 && !T_KeysDown.Length) {
        T_KeyDown(VK_ESCAPE), T_KeyUp(VK_ESCAPE)
        T_ClickOnTitle(hwnd)
        since := A_TickCount        ; more than a second between two clicks, so they are no double click
    }
    return false
}
T_ClickOnTitle(hwnd) {
    ; One click with the left button on the title bar, left of its buttons, where the window itself is
    ; to be seen. Then the cursor goes back to where it was.
    place := Buffer(8)
    DllCall("GetCursorPos", "Ptr", place)
    WinGetPos(&x, &y, &w, , hwnd)
    for part in [2, 3, 5] {
        DllCall("SetCursorPos", "Int", x + w // part, "Int", y + 12)
        Sleep(50)
        MouseGetPos(, , &under)
        if (under != hwnd)
            continue
        DllCall("mouse_event", "UInt", 0x02, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0)     ; MOUSEEVENTF_LEFTDOWN
        DllCall("mouse_event", "UInt", 0x04, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0)     ; MOUSEEVENTF_LEFTUP
        clicked := A_TickCount
        while (!WinActive(hwnd) && A_TickCount - clicked < 1000)
            Sleep(20)
        break
    }
    DllCall("SetCursorPos", "Int", NumGet(place, 0, "Int"), "Int", NumGet(place, 4, "Int"))
}
T_Front() {
    ; The window in front in words: program, class and title.
    hwnd := DllCall("GetForegroundWindow", "Ptr"), pid := 0, cls := "", title := ""
    if (!hwnd)
        return "no window"
    DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &pid)
    try cls := WinGetClass(hwnd)
    try title := WinGetTitle(hwnd)
    return ListedProcessName(pid) ", class " cls ", title '" title "'"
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
    previousLog := logVar, written := T_SANDBOX "\one-action.log"
    try FileDelete(written)
    logVar := written
    try
        action()
    finally
        logVar := previousLog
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
T_Exit(reason := "Menu") {
    ; Cleanup() is the OnExit handler. Keep what later tests need: the destroy hook, and this
    ; thread's own settings.
    global hWinEventHook
    hook := hWinEventHook, hWinEventHook := 0
    wasCritical := A_IsCritical, winDelay := A_WinDelay
    Cleanup(reason, 0)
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
    . (isAdmin ? "" : isOn ? " Start minimize-to-tray again, answer Yes to Windows' question, then change it." : " Turn on Run as Administrator, change it, then turn that off again.")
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
            said := T_DiagLog(() => FollowLoginTask(false, true, Make, there))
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

    Make(*) {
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
    ; The second switch is the one of the menu, which asks Windows, so look for that in the source.
    code := T_Source("ApplyAboutAndClose")
    Check(InStr(code, "setAdmin := HandleRunAsAdminToggle) {`n") && InStr(code, "`n    if (adminChanged)`n        setAdmin(pendingAdmin)`n}"), "the second switch is not the one of the menu")
    Check(InStr(T_Source("HandleRunAsAdminToggle"), "`n    SetRunAsAdmin(newValue)`n    if (newValue && compiled && (whose.guarded || !A_IsAdmin))`n        return TurnOn(was)")
        , "Windows is not asked for administrator rights right behind the second switch")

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
        Eq(LoginTaskNeedsUpdate(false, , (*) => task) " " LoginTaskNeedsUpdate(true, , (*) => task), row[3], "normal and elevated, " row[1])
    }
}
Test_ReasonOfARefusedLoginTaskIsLogged() {
    ; Microsoft says of ITaskFolder that ".." cannot be used in a task's path, so Windows refuses this name.
    global SCHED_TASK_NAME
    appTask := SCHED_TASK_NAME, answer := "", whose.adminRoot := T_KEY()
    SCHED_TASK_NAME := "minimize-to-tray-test\..\minimize-to-tray-test"
    try {
        said := T_DiagLog(() => answer := CreateOrUpdateScheduledTask(0, , true))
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
        said := T_DiagLog(() => RelaunchNonElevated(false, , (*) => Run(T_SANDBOX "\no such program.exe")))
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
    text := "Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again.", code := 0, said := ""
    try {
        for row in [["a No", 1223, "0 1 ", ""], ["a refusal", 5, "0 1 " text, "error 5, The reason."], ["a program that is gone", 0, "0 1 " text, "error 2, "]] {
            code := row[2], runAsAdminState := 1, was := whose.Clone(), whose.sid := UserSid()
            box := T_Said(() => said := T_DiagLog(() => TurnOn(was, (line, how := "") => AskForRights(line, Fails))))
            Eq(runAsAdminState " " cleanupRestoreOnExit " " T_Told(said), row[3], "setting, windows shown at the exit, and text after " row[1])
            Check(row[4] == "" ? said == "" : InStr(said, "ADMIN could not restart as administrator: " row[4]), "the log after " row[1] ": <" said ">")
            Eq(box, "", "message box after " row[1])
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
    ; The elevated copy that comes next makes the task anew. The rights and what Windows says to a change are played; the task is a
    ; real one, and the setting goes to a registry key of the tests. An elevated copy is one of a person whose every program is elevated.
    global runOnLoginState, runAsAdminState
    asked := 0, whose.adminRoot := T_KEY()
    try {
        for row in [["normal, on", false, 1, "0 1 "], ["normal, off", false, 0, "1 0 " T_RefusedText(false)]
            , ["elevated, on", true, 1, "1 1 " T_RefusedText(true)], ["elevated, off", true, 0, "1 0 " T_RefusedText(true)]] {
            elevated := row[2], enabled := row[3], T_LoginTask(A_ScriptFullPath)
            asked := 0, runOnLoginState := 1, runAsAdminState := enabled ? 0 : 1
            said := T_DiagLog(Changed)
            Eq(asked " " runAsAdminState " " T_Told(said), row[4], "changes tried, setting and text, " row[1])
            Eq(RegRead(SettingsKey("app", T_KEY()), APP_RUNAS_REG_VALUE, "none"), enabled, "setting in the registry, " row[1])
            Eq(T_TaskAfter(), A_ScriptFullPath ", 0", "the login task, " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        try RegDeleteKey(T_KEY())
        runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI(), UpdateRunAsAdminUI()
    }
    ; A normal copy that is turned on goes on with TurnOn() and never comes to the login task: look for that in the source.
    Check(InStr(T_Source("HandleRunAsAdminToggle"), "`n    SetRunAsAdmin(newValue)`n    if (newValue && compiled && (whose.guarded || !A_IsAdmin))`n        return TurnOn(was)")
        && !InStr(T_Source("TurnOn") T_Source("SetRunAsAdmin"), "FollowLoginTask("), "a normal copy that is turned on changes the login task")

    Changed() {
        SetRunAsAdmin(enabled, true), whose.guarded := false
        if (elevated || !enabled)
            FollowLoginTask(true, true, Refuses, , elevated)
    }
    Refuses(*) {
        asked++
        return false
    }
}
Test_SettingLeavesTheTaskOfAnotherAccount() {
    ; Run as Administrator is switched in an elevated copy, which sees the tasks of every account. Whose the task is, the rights and
    ; the change are played; the setting goes to a registry key of the tests.
    global runOnLoginState, runAsAdminState
    asked := 0, whose.adminRoot := T_KEY(), T_LoginTask(A_ScriptFullPath)
    try {
        for row in [["another account's task, on", "S-1-5-21-1-2-3-1002", 1, "0 1 "], ["another account's task, off", "S-1-5-21-1-2-3-1002", 0, "0 0 "]
            , ["this account's task, on", UserSid(), 1, "1 1 "], ["this account's task, off", UserSid(), 0, "1 0 "]] {
            task := { account: row[2], program: A_ScriptFullPath }, enabled := row[3]
            asked := 0, runOnLoginState := 1, runAsAdminState := enabled ? 0 : 1
            said := T_DiagLog(Changed)
            Eq(asked " " runAsAdminState " " T_Told(said), row[4], "changes made, setting and text, " row[1])
            Eq(RegRead(SettingsKey("app", T_KEY()), APP_RUNAS_REG_VALUE, "none"), enabled, "setting in the registry, " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        try RegDeleteKey(T_KEY())
        runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI(), UpdateRunAsAdminUI()
    }

    Changed() {
        SetRunAsAdmin(enabled, true), whose.guarded := false
        FollowLoginTask(true, true, Accepts, (*) => task, true)
    }
    Accepts(*) {
        asked++
        return true
    }
}
T_RunEntry() => DllCall("GetMenuState", "Ptr", A_TrayMenu.Handle, "UInt", 2, "UInt", 0x400, "UInt") & 8 ? 1 : 0       ; the third entry, Run on login: checked or not
Test_FailedRestartAsAdministratorLeavesTheLoginTask() {
    ; As the row above. The click on "on" has not changed the task, so the way back does not either. The task is a real one of this account;
    ; who the person is, is played. With the person's own task for a program that is gone the switch stays off, and nobody is told again.
    global runOnLoginState, runAsAdminState, aboutRunOnLoginCb
    code := 0, said := "", whose.adminRoot := T_KEY(), gone := T_SANDBOX "\gone.exe", other := "S-1-5-21-1-2-3-1002"
    text := "Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again."
    try {
        for row in [["a No", 1223, "0 1 0 ", A_ScriptFullPath, ""], ["a refusal", 5, "0 1 1 " text, A_ScriptFullPath, ""]
            , ["a No, the task's program is gone", 1223, "0 0 0 ", gone, ""], ["a refusal, the task's program is gone", 5, "0 0 1 " text, gone, ""]
            , ["a No, the task is another person's and its program is gone", 1223, "0 1 0 ", gone, other]
            , ["a refusal, the task is another person's and its program is gone", 5, "0 1 1 " text, gone, other]] {
            T_LoginTask(row[4]), runOnLoginState := 1, aboutRunOnLoginCb := { Value: 1 }
            code := row[2], was := whose.Clone(), was.sid := row[5], whose.sid := UserSid(), SetRunAsAdmin(1, true), whose.guarded := false
            box := T_Said(() => said := T_DiagLog(() => TurnOn(was, (line, how := "") => AskForRights(line, Fails), true, true)))
            StrReplace(said, "TOLD ", , , &times)
            Eq(runAsAdminState " " runOnLoginState " " times " " T_Told(said), row[3], "both settings, notifications and text after " row[1])
            Eq(T_RunEntry() " " aboutRunOnLoginCb.Value, runOnLoginState " " runOnLoginState, "Run on login in the menu and in About after " row[1])
            Eq(box, "", "message box after " row[1])
            Eq(T_TaskAfter(), row[4] ", 0", "the login task after " row[1])
            Eq(RegRead(SettingsKey("app", T_KEY()), APP_RUNAS_REG_VALUE, "none"), 0, "setting in the registry after " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        try RegDeleteKey(T_KEY())
        aboutRunOnLoginCb := 0, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI(), UpdateRunAsAdminUI()
    }

    Fails(*) {
        A_LastError := code
        throw Error("Launch Error (possibly related to RunAs):", , "The reason.`r`n")
    }
}
Test_TurnedOnTakesOverTheTaskOfAnotherCopy() {
    ; Only when that other copy is gone: Run as Administrator takes the task from no copy that is still there. An elevated copy after a
    ; click on "on", and at a start. The tasks are real ones of this account; the rights, what Windows says to the change, and another
    ; account's tasks, are played.
    global SCHED_TASK_NAME, runOnLoginState, runAsAdminState, aboutRunOnLoginCb
    appTask := SCHED_TASK_NAME, gone := T_SANDBOX "\gone.exe", made := "", accepts := false
    theirs := (*) => { account: "S-1-5-21-1-2-3-1002", program: A_AhkPath }
    theirsForThisCopy := (*) => { account: "S-1-5-21-1-2-3-1002", program: A_ScriptFullPath, elevated: true }
    SCHED_TASK_NAME := "minimize-to-tray-test"
    try {
        for row in [["after the click, its program is gone", gone, LoginTaskThere, true, true, true, "1 1 1 0 "]
            , ["without a click, its program is gone", gone, LoginTaskThere, false, true, true, "1 1 1 0 "]
            , ["after the click", A_AhkPath, LoginTaskThere, true, true, true, " 1 1 0 "]
            , ["without a click", A_AhkPath, LoginTaskThere, false, true, true, " 1 1 0 "]
            , ["after the click, another account's", A_AhkPath, theirs, true, true, true, " 1 1 0 "]
            , ["without a click, another account's that starts this program", A_AhkPath, theirsForThisCopy, false, true, true, " 1 1 0 "]
            , ["after the click, with normal rights", A_AhkPath, LoginTaskThere, true, false, true, " 1 1 0 "]
            , ["after the click, refused", A_AhkPath, LoginTaskThere, true, true, false, " 1 1 0 "]
            , ["after the click, refused, its program is gone", gone, LoginTaskThere, true, true, false, "1 0 0 1 " T_GoneText(true)]] {
            T_LoginTask(row[2])
            there := row[3], isClick := row[4], isAdmin := row[5], accepts := row[6]
            made := "", runOnLoginState := 1, runAsAdminState := 1, aboutRunOnLoginCb := { Value: 1 }
            said := T_DiagLog(() => FollowLoginTask(isClick, true, Make, there, isAdmin))
            StrReplace(said, "TOLD ", , , &times)
            Eq(made " " runOnLoginState " " aboutRunOnLoginCb.Value " " times " " T_Told(said), row[7], "task made as administrator, state, switch in About, notifications and text, " row[1])
            Eq(LoginTaskThere().program, row[2], "program of the task that Windows has, " row[1])
        }
    } finally {
        T_DeleteLoginTask()
        SCHED_TASK_NAME := appTask, aboutRunOnLoginCb := 0, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI()
    }

    Make(elevated, *) {
        made .= elevated
        return accepts
    }
}
Test_OnlyAClickPassesTheWordForTheLoginTask() {
    ; The word told the elevated copy to take the login task from another copy that is still there. No copy does that any more (the row
    ; above), so nobody passes the word and nobody reads it. What a click starts is played with a No; the ways to it stand in the source.
    global runAsAdminState
    word := "/takelogintask", started := "", was := whose.Clone(), whose.sid := UserSid()
    try {
        T_DiagLog(() => TurnOn(was, (line, how := "") => AskForRights(line, Fails)))
        Eq(started, '*RunAs "' A_ScriptFullPath '" /elevating ' ProcessExist(), "start after a click")
    } finally {
        runAsAdminState := 0
        UpdateRunAsAdminUI()
    }
    Check(InStr(T_Source("HandleRunAsAdminToggle"), " TurnOn(was)"), "HandleRunAsAdminToggle() does not start the app as administrator with TurnOn()")
    for name in ["ToggleRunAsAdminFromMenu", "ApplyAboutAndClose"]
        Check(InStr(T_Source(name), "HandleRunAsAdminToggle"), name "() does not go by HandleRunAsAdminToggle()")
    code := FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8")
    StrReplace(code, word, , , &places)
    Eq(places, 0, "places with the word")
    Check(InStr(T_Source("AskPerson"), "ask('`"' A_ScriptFullPath '`" /elevating ' ProcessExist(), RunWaitWithBoxes)"), "test setup: the start as administrator of the app's own accord")

    Fails(command, *) {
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
    root := whose.root, asked := 0, accepts := false, mine := { account: UserSid(), program: A_AhkPath }
    whose.root := T_KEY(), key := SettingsKey("run")
    try {
        for row in [["no task", "C:\old.exe", 0, true, "1 gone"], ["this account's task", "C:\old.exe", mine, true, "1 gone"]
            , ["no task, refused", "C:\old.exe", 0, false, "1 C:\old.exe"]
            , ["another account's task", "C:\old.exe", { account: "S-1-5-21-1-2-3-1002", program: A_ScriptFullPath }, true, "0 C:\old.exe"]
            , ["no old value", "", 0, true, "0 gone"]] {
            try RegDeleteKey(key)
            if (row[2] != "")
                RegWrite(row[2], "REG_SZ", key, RUN_REG_VALUE)
            task := row[3], accepts := row[4], asked := 0
            MoveRunValueToLoginTask(Make, (*) => task)
            Eq(asked " " RegRead(key, RUN_REG_VALUE, "gone"), row[5], "changes tried and old value, " row[1])
        }
    } finally {
        try RegDeleteKey(T_KEY())
        whose.root := root
    }
    ; Only the packed app does it at its start, so look for that in the source.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(InStr(code, "`n    if (A_IsCompiled)`n        MoveRunValueToLoginTask()`n"), "the start does not call MoveRunValueToLoginTask()")

    Make(*) {
        asked++
        return accepts
    }
}
Test_LoginTaskOfAnotherAccountIsLeftAlone() {
    ; A program that only this account cannot see looks gone, too. The tasks are real ones of this account; who the person is, is played.
    global runOnLoginState
    gone := T_SANDBOX "\gone.exe", other := "S-1-5-21-1-2-3-1002"
    try {
        for row in [["", gone, "1 1 1"], [UserSid(), gone, "1 1 1"], [other, gone, "0 0 0"], [other, A_ScriptFullPath, "0 1 1"]
            , ["", "", "0 1 1"], [other, "", "0 0 0"]] {
            whose.sid := row[1], T_LoginTask(row[2]), there := LoginTaskThere(), what := (row[2] == "") ? "no program" : row[2]
            Check(there && there.program == row[2] && IsPersonsTask(there, UserSid()), "test setup: the task for " what " is not there as it should be, or is not this account's")
            Eq(LoginTaskNeedsUpdate(false) " " LoginTaskNeedsUpdate(true) " " LoginTaskNeedsUpdate(true, true), row[3], "normal, elevated and at the uninstall, task for " what ", the person '" row[1] "'")
        }
        whose.sid := other, T_LoginTask(gone), runOnLoginState := 1
        FollowLoginTask(false, true)
        Eq(T_TaskAfter(), gone ", 0", "another account's task after a start")
    } finally {
        DeleteTask(SCHED_TASK_NAME)
        runOnLoginState := 0, UpdateRunOnLoginUI()
    }
}
Test_OwnLoginTaskWithoutAProgramGoesAtTheUninstall() {
    Eq(T_UninstallWithATaskWithoutAProgram("uninstall own task", ""), "settings gone, task gone", "after the uninstall")
}
Test_LoginTaskWithoutAProgramOfAnotherAccountStays() {
    Eq(T_UninstallWithATaskWithoutAProgram("uninstall other task", "S-1-5-21-1-2-3-1002"), "settings on, task there", "after the uninstall")
}
T_UninstallWithATaskWithoutAProgram(name, person) {
    ; What the uninstall leaves. The task is a real one of this account; who the person is, is played. Only the compiled app deletes its login
    ; task there, but the relaunch task of an old version always goes with it. So that one's name is the login task's here.
    global SCHED_TASK_NAME
    own := SCHED_TASK_NAME, after := ""
    try {
        SCHED_TASK_NAME := "minimize-to-tray-relaunch"
        T_InTheHook(name, Play)
    } finally
        SCHED_TASK_NAME := own
    return after

    Play(pair) {
        DirDelete(pair.programs "\minimize-to-tray-protected", true), whose.sid := person
        T_LoginTask("")
        there := LoginTaskThere()
        if (!there || there.program != "" || !IsPersonsTask(there, UserSid())) {
            Check(false, "test setup: " (there ? "the task names '" there.program "' and is of the account '" there.account "'" : "there is no task"))
            return
        }
        after := "settings " T_Uninstalls().state ", task " (TaskIsThere(SCHED_TASK_NAME) ? "there" : "gone")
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
T_LoginTask(path, name := SCHED_TASK_NAME) {
    ; As CreateOrUpdateScheduledTask() writes it, but it never starts: it has no trigger.
    svc := ComObject("Schedule.Service")
    svc.Connect()
    task := svc.NewTask(0)
    action := task.Actions.Create(0)
    action.Path := A_WinDir "\System32\cmd.exe"
    action.Arguments := '/c start "" "' path '"'
    svc.GetFolder("\").RegisterTaskDefinition(name, task, 6, "", "", 3)
}
T_Record(hwnd) => { hwnd: hwnd, pid: 6, procName: "a.exe", procPath: "C:\a.exe", appPath: "C:\a.exe", title: "t" }
T_ForgetRecords() {
    ; As in a new start.
    global hiddenRecords := [], hiddenRecordsLoaded := false
}
; Rows for Run as Administrator: SetRunAsAdmin() writes no registry here, since the app is not compiled.
T_SettingIsOff() {
    ; As in a new start with the setting off: whatever is marked stays so.
    global runAsAdminState := 0
    DllCall("RemovePropW", "Ptr", scriptGuiHwnd, "Str", "minimize-to-tray.HandOver.v1", "Ptr")
    UpdateRunAsAdminUI()
}
T_NewStart() {
    ; As after a crash: the windows are still hidden, and the new copy knows only what is in the file
    ; and on the windows.
    CloseRescue()
    for name, group in Groups
        ShellNotifyDelete(group.trayUid)
    Groups.Clear()
    T_ForgetRecords()
    RescueOrphanedWindows()
}
T_Prop(hwnd, name) => DllCall("GetPropW", "Ptr", hwnd, "Str", "minimize-to-tray." name, "Ptr")
T_SetProp(hwnd, name, value) => Check(DllCall("SetPropW", "Ptr", hwnd, "Str", "minimize-to-tray." name, "Ptr", value), "test setup: " name " on a window")
T_Marks(hwnd) {
    mark := T_Prop(hwnd, "Hidden"), holder := T_Prop(hwnd, "Holder")
    return mark ? (holder ? "mark and holder" : "only a mark") : (holder ? "only a holder" : "none")
}
T_Words() {
    ; How many records in the file say that their window has the mark.
    StrReplace(FileRead(HIDDEN_STATE_FILE, "UTF-8"), '"marked":1}', , , &words)
    return words
}
T_Offered(windows) {
    ; Which of these windows the rescue dialog lists, by their place in the list given.
    out := ""
    for i, hwnd in windows {
        for entry in RescueDialogEntries()
            out .= (entry.hwnd == hwnd) ? (out == "" ? "" : " ") i : ""
    }
    return out
}
T_StrikeFromFile(hwnd) {
    left := []
    for entry in HiddenState_Read() {
        if (entry.hwnd != hwnd)
            left.Push(entry)
    }
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(left)), "test setup: the file was not written")
}
Test_WindowIsMarkedBeforeItIsHidden() {
    ; The record is written before the window is hidden, and that walks the list of records, so
    ; that is where this looks.
    global hiddenRecords
    w := Victim("plain", 100, 100, "mtt marked")[1]
    SetRunAsAdmin(1)
    seen := "", from := A_NowUTC
    hiddenRecords := T_WatchedRecords()
    hiddenRecords.onWalk := () => seen := (Visible(w) ? "visible" : "hidden") ", " T_Marks(w)
    HideAndStash(w)
    Eq(Visible(w), 0, "test setup: visible after the hide")
    Eq(seen, "visible, mark and holder", "the window when its record is written")
    since := T_Prop(w, "Hidden")
    Check(since >= from && since <= A_NowUTC, "time in the mark: " since)
    Check(T_Prop(scriptGuiHwnd, "HandOver.v1"), "this copy has no number")
    Eq(T_Prop(w, "Holder"), T_Prop(scriptGuiHwnd, "HandOver.v1"), "number on the window")
    Eq(T_Words(), 1, "records with the word")
}
Test_MarkGoesWhenTheWindowIsShown() {
    ways := ["a click", "the rescue dialog", "the exit", "the uninstall"]
    w := Victim("plain", 100, 100, "mtt shown 1", "mtt shown 2", "mtt shown 3", "mtt shown 4")
    SetRunAsAdmin(1)
    for i, how in ways {
        HideAndStash(w[i])
        Eq(Visible(w[i]) " " T_Marks(w[i]), "0 mark and holder", "test setup: the window before " how)
        switch i {
            case 1: ClickTray(WM_LBUTTONUP)
            case 2: T_NewStart(), OnRescueRestoreAll()
            case 3: T_Exit()
            case 4: ShowWindowsBeforeUninstall()
        }
        Eq(Visible(w[i]), 1, "test setup: visible after " how)
        Eq(T_Marks(w[i]), "none", "marks after " how)
    }
}
Test_RefusedHideLeavesNoMark() {
    w := Victim("nohide", 100, 100, "mtt unhidable, setting on")[1]
    SetRunAsAdmin(1)
    HideAndStash(w)
    Eq(Visible(w), 1, "test setup: still visible")
    Eq(T_Marks(w), "none", "marks after the refused hide")
    Eq(SavedHwnds().Count, 0, "windows in the state file")
}
Test_WindowThatStaysHiddenKeepsItsMark() {
    global cleanupRestoreOnExit
    stuck := Victim("noshow", 100, 100, "mtt unshowable, setting on")[1]
    left := Victim("plain", 500, 100, "mtt left hidden, setting on")[1]
    SetRunAsAdmin(1)
    HideAndStash(stuck)
    T_Exit()
    Eq(Visible(stuck), 0, "test setup: visible after the exit")
    Eq(T_Marks(stuck), "mark and holder", "a window that the exit could not show")
    Eq(T_Prop(scriptGuiHwnd, "HandOver.v1"), 0, "number of this copy after the exit")
    T_NewStart()
    Eq(T_Offered([stuck]), "1", "offered by the next start")
    OnRescueCancel()
    HideAndStash(left)
    cleanupRestoreOnExit := false
    try {
        T_Exit()
    } finally {
        cleanupRestoreOnExit := true
    }
    Eq(Visible(left), 0, "test setup: visible after Leave Hidden")
    Eq(T_Marks(left), "mark and holder", "a window after Leave Hidden")
}
Test_MarkGoesWhenTheProgramShowedItsWindow() {
    w := Victim("plain", 100, 100, "mtt shown while no copy ran", "mtt shown while the dialog was open")
    SetRunAsAdmin(1)
    HideAndStash(w[1]), HideAndStash(w[2])
    WinShow(w[1])
    T_NewStart()
    Eq(T_Offered(w), "2", "offered")
    Eq(T_Marks(w[1]), "none", "marks on the window shown while no copy ran")
    WinShow(w[2])
    OnRescueCancel()
    Eq(T_Marks(w[2]), "none", "marks on the window shown while the dialog was open")
    Eq(SavedHwnds().Count, 0, "windows in the state file")
}
Test_MarkedRecordCountsOnlyWithTheMark() {
    ; Without its mark such a window was brought back by a copy that does not write the file, and
    ; hidden by its own program after that. A record without the word counts as ever.
    w := Victim("plain", 100, 100, "mtt old record", "mtt marked record", "mtt record without its mark")
    SetRunAsAdmin(1)
    for hwnd in w
        HideAndStash(hwnd)
    entries := HiddenState_Read()
    for entry in entries {
        if (entry.hwnd == w[1])
            entry.DeleteProp("marked")
    }
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(entries)), "test setup: the file was not written")
    UnmarkWindow(w[1]), UnmarkWindow(w[3])
    T_NewStart()
    Eq(T_Offered(w), "1 2", "offered")
    Check(!SavedHwnds().Has(w[3]), "the record without its mark is still in the file")
}
Test_WordInARecordSurvivesARewrite() {
    marked := '{"hwnd":5,"pid":6,"procName":"a.exe","procPath":"C:\\a.exe","appPath":"C:\\a.exe","title":"t","hiddenAt":"2026-01-01T00:00:00Z","marked":1}'
    Check(HiddenState_AtomicWrite('{"version":1,"windows":[' marked "]}"), "test setup: the file was not written")
    HiddenState_Append(T_Record(6))
    Check(InStr(FileRead(HIDDEN_STATE_FILE, "UTF-8"), marked), "another copy's record was changed")
    T_ForgetRecords()
    HiddenState_Append(T_Record(7))
    Check(InStr(FileRead(HIDDEN_STATE_FILE, "UTF-8"), marked), "a record of this copy was changed")
    Eq(T_SavedList(), "5 6 7", "records")
    Eq(T_Words(), 1, "records with the word")
}
Test_WindowKnownOnlyByItsMarkIsOffered() {
    w := Victim("plain", 100, 100, "mtt only marked")[1]
    SetRunAsAdmin(1)
    HideAndStash(w)
    T_SetProp(w, "Hidden", 20260102030405)
    T_StrikeFromFile(w)
    T_NewStart()
    Eq(T_Offered([w]), "1", "offered")
    if (!IsObject(rescueGui))
        return
    entry := rescueGui.entries[1], path := ProcessGetPath(WinGetPID(w))
    Eq(entry.procName "|" entry.procPath "|" entry.appPath "|" entry.title "|" entry.hiddenAt
        , ProcessGetName(WinGetPID(w)) "|" path "|" path "|mtt only marked|2026-01-02T03:04:05Z", "what the dialog knows about it")
    OnRescueCancel()
    Eq(Tracked(), 1, "tracked windows")
    Check(SavedHwnds().Has(w), "no record of the window that is in the tray now")
    Eq(T_Words(), 1, "records with the word")
    Eq(T_Prop(w, "Hidden"), 20260102030405, "time in the mark")
}
Test_WindowOfAnotherRunningCopyIsLeftToIt() {
    ; A window with the title and the property of that copy's stub window stands in for it.
    w := Victim("plain", 100, 100, "mtt of another copy", "mtt of a copy that is gone", "mtt of another copy, in no file")
    SetRunAsAdmin(1)
    for i, hwnd in w {
        HideAndStash(hwnd)
        T_SetProp(hwnd, "Holder", i == 2 ? 4712 : 4711)
    }
    T_StrikeFromFile(w[3])
    other := Gui(, "minimize-to-tray-stub")
    try {
        for name in ["HandOver.v1", "Rest.v1"] {
            T_SetProp(other.Hwnd, name, 4711)
            T_NewStart()
            Eq(T_Offered(w), "2", "offered beside a copy with " name)
            for record in HiddenState_Records()
                Check(record.hwnd != w[1], "this copy counts the other one's record as its own, beside " name)
            HiddenState_Append(T_Record(5))
            Check(SavedHwnds().Has(w[1]), "the other copy's record is not in the file any more, beside " name)
            Eq(T_Prop(w[1], "Holder") " " T_Prop(w[3], "Holder"), "4711 4711", "numbers on the other copy's windows, beside " name)
            DllCall("RemovePropW", "Ptr", other.Hwnd, "Str", "minimize-to-tray." name, "Ptr")
        }
        T_NewStart()
        Eq(T_Offered(w), "1 2 3", "offered once that copy is gone")
    } finally {
        other.Destroy()
    }
}
T_TakenMeanwhile(act, after) {
    ; The rescue dialog of this copy is open, and another copy takes one of its windows, with a
    ; record of its own. A window with the title and the property of that copy's stub window
    ; stands in for it.
    w := Victim("plain", 100, 100, "mtt taken meanwhile", "mtt still free")
    SetRunAsAdmin(1)
    HideAndStash(w[1]), HideAndStash(w[2])
    T_NewStart()
    Eq(T_Offered(w), "1 2", "test setup: offered")
    other := Gui(, "minimize-to-tray-stub")
    try {
        T_SetProp(other.Hwnd, "HandOver.v1", 4711)
        T_SetProp(w[1], "Holder", 4711), T_SetProp(w[1], "Hidden", 20260102030405)
        entries := HiddenState_Read()
        for entry in entries {
            if (entry.hwnd == w[1])
                entry.hiddenAt := "2026-01-02T03:04:05Z"
        }
        Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(entries)), "test setup: the file was not written")
        theirs := T_SavedText(w[1])
        Check(InStr(theirs, "2026-01-02T03:04:05Z"), "test setup: the other copy's record: " theirs)
        act()
        Eq(Visible(w[1]), 0, "visible after " after)
        Eq(HwndToGroup(w[1]), "", "tray entry of this copy after " after)
        Eq(T_Prop(w[1], "Hidden"), 20260102030405, "time in the mark after " after)
        Eq(T_Prop(w[1], "Holder"), 4711, "number on the window after " after)
        Eq(T_SavedText(w[1]), theirs, "the other copy's record after " after)
        HiddenState_Append(T_Record(5))
        Eq(T_SavedText(w[1]), theirs, "the other copy's record after the next hide")
    } finally {
        other.Destroy()
    }
}
T_SavedText(hwnd) => RegExMatch(FileRead(HIDDEN_STATE_FILE, "UTF-8"), '\{"hwnd":' hwnd ',[^}]*\}', &m) ? m[0] : "none"
Test_WindowTakenMeanwhileIsNotRestored() => T_TakenMeanwhile(OnRescueRestoreAll, "Restore All")
Test_WindowTakenMeanwhileDoesNotGoToThisTray() => T_TakenMeanwhile(OnRescueCancel, "Send All to Tray")
Test_WindowTakenMeanwhileIsNotShownByTheExit() => T_TakenMeanwhile(T_Exit, "the exit")
Test_WindowThatNobodyTookIsHandledAsBefore() {
    w := Victim("plain", 100, 100, "mtt free 1", "mtt free 2", "mtt free 3")
    SetRunAsAdmin(1)
    for i, way in [[OnRescueRestoreAll, "Restore All"], [OnRescueCancel, "Send All to Tray"], [T_Exit, "the exit"]] {
        HideAndStash(w[i])
        T_NewStart()
        Eq(T_Offered(w), String(i), "test setup: offered before " way[2])
        way[1].Call()
        state := (Visible(w[i]) ? "visible" : "hidden") ", " T_Marks(w[i]) ", " (SavedHwnds().Has(w[i]) ? "a record" : "no record")
        Eq(state, i == 2 ? "hidden, mark and holder, a record" : "visible, none, no record", "the window after " way[2])
        Eq(HwndToGroup(w[i]) != "", i == 2, "in the tray after " way[2])
        if (i == 2)
            Eq(T_Prop(w[i], "Holder"), OwnNumber(), "number on the window in the tray"), ClickTray(WM_LBUTTONUP)
    }
}
T_OtherCopyTakes(hwnd, marks) {
    ; Another copy, from another folder, takes a window that this copy's rescue dialog offers. With
    ; Run as Administrator on there it marks the window. Returns its record as it stands in the file.
    entries := HiddenState_Read()
    for entry in entries {
        if (entry.hwnd != hwnd)
            continue
        entry.hiddenAt := "2026-01-02T03:04:05Z"
        if (marks)
            entry.marked := 1
        else
            entry.DeleteProp("marked")
    }
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(entries)), "test setup: the file was not written")
    if (marks)
        T_SetProp(hwnd, "Holder", 4711), T_SetProp(hwnd, "Hidden", 20260102030405)
    else
        UnmarkWindow(hwnd)
    theirs := T_SavedText(hwnd)
    Check(InStr(theirs, "2026-01-02T03:04:05Z") && (InStr(theirs, "marked") ? 1 : 0) == marks, "test setup: the other copy's record: " theirs)
    return theirs
}
Test_NextHideKeepsWhatAnotherCopyWrote() {
    ; That copy has the setting off, so the window has no mark any more, only its record.
    w := Victim("plain", 100, 100, "mtt with the other copy", "mtt hidden with the dialog open")
    SetRunAsAdmin(1)
    HideAndStash(w[1])
    T_NewStart()
    Eq(T_Offered(w), "1", "test setup: offered")
    theirs := T_OtherCopyTakes(w[1], false)
    HideAndStash(w[2])
    Eq(T_SavedText(w[1]), theirs, "the other copy's record after the hide of another window")
    T_NewStart()
    Eq(T_Offered(w), "1 2", "offered once both copies are gone")
}
Test_LeaveHiddenKeepsWhatAnotherCopyWrote() {
    global cleanupRestoreOnExit
    w := Victim("plain", 100, 100, "mtt with the other copy at the exit")
    SetRunAsAdmin(1)
    HideAndStash(w[1])
    T_NewStart()
    Eq(T_Offered(w), "1", "test setup: offered")
    theirs := T_OtherCopyTakes(w[1], false)
    cleanupRestoreOnExit := false
    try {
        T_Exit()
    } finally {
        cleanupRestoreOnExit := true
    }
    Eq(Visible(w[1]), 0, "visible after Leave Hidden")
    Eq(T_SavedText(w[1]), theirs, "the other copy's record after Leave Hidden")
    T_NewStart()
    Eq(T_Offered(w), "1", "offered once both copies are gone")
}
Test_NextHideKeepsAnotherCopysMark() {
    ; The other way round: this copy has the setting off, the other one has it on.
    w := Victim("plain", 100, 100, "mtt marked by the other copy", "mtt hidden with the dialog open")
    HideAndStash(w[1])
    T_NewStart()
    Eq(T_Offered(w), "1", "test setup: offered")
    other := Gui(, "minimize-to-tray-stub")
    try {
        T_SetProp(other.Hwnd, "HandOver.v1", 4711)
        theirs := T_OtherCopyTakes(w[1], true)
        HideAndStash(w[2])
        Eq(T_SavedText(w[1]), theirs, "the other copy's record after the hide of another window")
    } finally {
        other.Destroy()
    }
    ; That copy showed the window, and its own program has hidden it since.
    UnmarkWindow(w[1])
    T_NewStart()
    Eq(T_Offered(w), "2", "offered once both copies are gone")
}
Test_RecordOfACopyThatIsGoneIsReplaced() {
    ; It marked the window and wrote that down, and it ended before this dialog is answered.
    w := Victim("plain", 100, 100, "mtt of a copy that came and went")
    HideAndStash(w[1])
    T_NewStart()
    Eq(T_Offered(w), "1", "test setup: offered")
    T_OtherCopyTakes(w[1], true)
    OnRescueCancel()
    Eq(T_Marks(w[1]) ", " T_Words(), "none, 0", "marks on the window, and records with the word")
    T_NewStart()
    Eq(T_Offered(w), "1", "offered by the next start")
}
Test_OpenDialogChangesNoRecordOfOneCopy() {
    ; Setting off and no other copy: the file is to be what version 1.0.38 writes.
    w := Victim("plain", 100, 100, "mtt one copy 1", "mtt one copy 2", "mtt one copy 3")
    HideAndStash(w[1]), HideAndStash(w[2])
    for record in HiddenState_Records()
        record.hiddenAt := "2026-01-02T03:04:05Z"
    Check(HiddenState_Save(HiddenState_Records()), "test setup: not saved")
    T_NewStart()
    Eq(T_Offered(w), "1 2", "test setup: offered")
    before := FileRead(HIDDEN_STATE_FILE, "UTF-8")
    HideAndStash(w[3])
    Eq(FileRead(HIDDEN_STATE_FILE, "UTF-8"), SubStr(before, 1, -2) "," T_SavedText(w[3]) "]}", "the file after the hide of a third window")
}
Test_LeftOverMarksGoOnceTheRecordIsSaved() {
    global HIDDEN_STATE_FILE
    w := Victim("plain", 100, 100, "mtt left over", "mtt left over, in no file", "mtt left over, not saved")
    SetRunAsAdmin(1)
    for hwnd in w
        HideAndStash(hwnd)
    T_StrikeFromFile(w[2])
    T_SettingIsOff()
    T_NewStart()
    Eq(T_Offered(w), "1 2 3", "offered")
    stateFile := HIDDEN_STATE_FILE
    for entry in RescueDialogEntries() {        ; the window in no file is the last one
        if (entry.hwnd == w[3])
            HIDDEN_STATE_FILE := T_SANDBOX "\no such folder\hidden.json"
        try {
            StashAlreadyHidden(entry)
        } finally {
            HIDDEN_STATE_FILE := stateFile
        }
    }
    Eq(T_Marks(w[1]), "none", "marks on a window from the file")
    Eq(T_Marks(w[2]), "none", "marks on a window that was in no file")
    Eq(T_Marks(w[3]), "mark and holder", "a window whose record could not be saved")
    Eq(SavedHwnds().Count, 3, "windows in the state file")
    Eq(T_Words(), 0, "records with the word")
    T_NewStart()
    Eq(T_Offered(w), "1 2 3", "offered by the start after that")
}
Test_SettingOffLeavesNoTrace() {
    ; The file is to be what version 1.0.38 writes.
    Eq(IsRunAsAdminEnabled(), 0, "test setup: the setting")
    w := Victim("plain", 100, 100, "mtt no trace 1", "mtt no trace 2")
    HideAndStash(w[1]), HideAndStash(w[2])
    list := ""
    for i, record in HiddenState_Records() {
        pid := WinGetPID(w[i]), path := StrReplace(ProcessGetPath(pid), "\", "\\")
        list .= (i > 1 ? "," : "") '{"hwnd":' w[i] ',"pid":' pid ',"procName":"' ProcessGetName(pid) '","procPath":"' path '","appPath":"' path
            . '","title":"mtt no trace ' i '","hiddenAt":"' record.hiddenAt '"}'
    }
    NoTrace("after the hide")
    T_NewStart()
    Eq(T_Offered(w), "1 2", "offered")
    NoTrace("after the next start")
    OnRescueCancel()
    NoTrace("back in the tray")

    NoTrace(moment) {
        Eq(FileRead(HIDDEN_STATE_FILE, "UTF-8"), '{"version":1,"windows":[' list "]}", "the file " moment)
        Eq(T_Marks(w[1]) ", " T_Marks(w[2]), "none, none", "marks " moment)
        Eq(T_Prop(scriptGuiHwnd, "HandOver.v1"), 0, "number of this copy " moment)
    }
}
Test_TurningTheSettingOnMarksTheTray() {
    ; Off again as after a No to Windows' question.
    if (A_IsAdmin) {
        Check(false, "test setup: this row needs normal rights, an elevated copy leaves the marks to the next one")
        return
    }
    w := Victim("plain", 100, 100, "mtt hidden before 1", "mtt hidden before 2")
    HideAndStash(w[1]), HideAndStash(w[2])
    for record in HiddenState_Records()
        record.hiddenAt := "2026-01-02T03:04:05Z"
    Check(HiddenState_Save(HiddenState_Records()), "test setup: not saved")
    before := FileRead(HIDDEN_STATE_FILE, "UTF-8")
    SetRunAsAdmin(1)
    own := T_Prop(scriptGuiHwnd, "HandOver.v1")
    Check(own, "this copy has no number")
    for i, hwnd in w
        Eq(T_Prop(hwnd, "Hidden") " " T_Prop(hwnd, "Holder"), "20260102030405 " own, "time and number on window " i)
    Eq(T_Words(), 2, "records with the word")
    SetRunAsAdmin(0)
    for i, hwnd in w
        Eq(T_Marks(hwnd), "none", "marks on window " i " with the setting off again")
    Eq(T_Prop(scriptGuiHwnd, "HandOver.v1"), 0, "number of this copy with the setting off again")
    Eq(FileRead(HIDDEN_STATE_FILE, "UTF-8"), before, "the file with the setting off again")
}
T_Fails(code) {
    throw OSError(code)
}
T_Found(found) => found.sid ", error " found.error
Test_PersonOfTheSameNameIsNotLookedUp() {
    asked := false
    Lookup(name) {
        asked := true
        T_Fails(1355)
    }
    ; A capital A with two dots and a small one.
    for name, mine in Map("PC\Ann", "PC\Ann", "DOMAIN\ann", "Domain\ANN", "PC\" Chr(0xC4), "pc\" Chr(0xE4)) {
        person := name, process := mine       ; a nested function does not see the variables of a loop
        found := FindPerson(() => person, () => process, () => "S-mine", Lookup)
        Eq(T_Found(found), "S-mine, error 0", "the person when the session is " name "'s and the process " mine "'s")
    }
    Eq(asked, false, "a name was looked up")
}
Test_OtherPersonIsLookedUp() {
    asked := ""
    Lookup(name) {
        asked := name
        return "S-other"
    }
    mine := () => "S-mine"
    Eq(T_Found(FindPerson(() => "PC\Ann", () => "PC\Admin", mine, Lookup)), "S-other, error 0", "the person")
    Eq(asked, "PC\Ann", "name looked up")
    Eq(T_Found(FindPerson(() => "PC\Ann", () => "PC2\Ann", mine, Lookup)), "S-other, error 0", "the person, with the same name in another domain")
    Eq(T_Found(FindPerson(() => "PC\Ann", () => T_Fails(1351), mine, Lookup)), "S-other, error 0", "the person, when the process's own name is not known")
    Eq(T_Found(FindPerson(() => "PC\Ann", () => "PC\Admin", mine, (*) => T_Fails(1355))), ", error 1355", "after a lookup that failed")
    Eq(T_Found(FindPerson(() => T_Fails(7022), () => "PC\Admin", mine, Lookup)), ", error 7022", "when Windows does not say whose session it is")
}
Test_RealQuestionsNameThisAccount() {
    Eq(T_Found(FindPerson(, , , (*) => T_Fails(1355))), UserSid() ", error 0", "the person, without a lookup")
    Eq(LookupSid(SessionAccount()), UserSid(), "the lookup of " SessionAccount())
    code := 0
    try LookupSid("mtt-no-such-domain\mtt-nobody")
    catch OSError as e
        code := e.Number
    Check(code, "the lookup of a name that does not exist has no error number")
}
T_Decide(words, &asked := "") {
    ; DecideWhose() for a process as the words say: elevated, elevating, hook, own-on (the setting of
    ; its own account), on (the person's), closed (Windows does not let it read that one),
    ; all (everything of the person is elevated), alone (nobody waits for it), unknown (the person is not found), nameless (its own SID is not found), no-folder, and
    ; copy-S-... (a protected copy, for that SID). The person is S-person. The process is S-mine when it is elevated or a protected copy, else
    ; S-person as well; visitor: a normal copy that runs as another account, S-mine.
    list := ""
    has(word) => InStr(" " words " ", " " word " ") ? true : false
    note(what) {
        list .= (list == "" ? "" : " ") what
    }
    person(*) {
        note("person")
        return has("unknown") ? { sid: "", error: 1355 } : { sid: "S-person", error: 0 }
    }
    ownSetting(this_, root) {
        note(root == "HKEY_CURRENT_USER" ? "own-setting" : "own-setting of " root)
        return has("own-on")
    }
    setting(this_, root) {
        note(root == "HKEY_USERS\S-person" ? "setting" : "setting of " root)
        if (has("closed"))
            T_Fails(5)
        return has("on")
    }
    folder(this_, sid) {
        note("folder")
        if (has("no-folder"))
            T_Fails(3)
        return "folder of " sid
    }
    answer := DecideWhose({ elevated: has("elevated"), elevating: has("elevating"), hook: has("hook"), waits: (*) => has("elevating") && !has("alone"), allElevated: (*) => has("all")
        , copyOf: (RegExMatch(words, "copy-(\S+)", &m) ? m[1] : ""), own: (*) => has("nameless") ? T_Fails(6) : (has("elevated") || has("visitor") || InStr(words, "copy-")) ? "S-mine" : "S-person", person: person
        , ownSetting: ownSetting, setting: setting, folder: folder })
    asked := list
    return answer
}
Test_WhoseSettingsAndFolder() {
    own := "HKEY_CURRENT_USER, own folder, ", persons := "HKEY_USERS\S-person, folder of S-person, "
    ; A normal copy: always its own. An elevated one: the person's once the setting is on there. A
    ; protected copy: the person's, with the setting on or off.
    rows := [
        ["",                                    own "marks",                    "own-setting"],
        ["own-on",                              own "marks",                    "own-setting person folder"],
        ["own-on unknown",                      own "marks, message 1 for 1355", "own-setting person"],
        ["own-on no-folder",                    own "marks, message 1 for 3",   "own-setting person folder"],
        ["own-on elevating",                    own "marks",                    "own-setting person folder"],
        ["own-on unknown hook",                 own "marks",                    ""],
        ["own-on visitor",                      own "marks",                    "own-setting person"],
        ["own-on visitor no-folder",            own "marks",                    "own-setting person"],
        ["visitor",                             own "marks",                    "own-setting"],
        ["elevated",                            own "no marks",                 "person setting"],
        ["elevated own-on",                     own "no marks",                 "person setting"],
        ["elevated elevating",                  own "no marks",                 "person setting"],
        ["elevated no-folder",                  own "no marks",                 "person setting"],
        ["elevated on",                         persons "marks",                "person setting folder"],
        ["elevated on elevating",               persons "marks",                "person setting folder"],
        ["elevated on hook",                    persons "marks",                "person setting folder"],
        ["elevated closed",                     own "no marks",                 "person setting"],
        ["elevated closed own-on",              own "no marks",                 "person setting"],
        ["elevated closed elevating",           own "no marks, end with 0x20000005", "person setting"],
        ["elevated closed elevating own-on",    own "no marks, end with 0x20000005", "person setting"],
        ["elevated closed elevating hook",      own "no marks",                 "person setting"],
        ["elevated copy-S-person closed",       persons "marks",                "person folder"],
        ["elevated unknown",                    own "no marks",                 "person"],
        ["elevated unknown own-on",             own "no marks",                 "person"],
        ["elevated unknown elevating",          own "no marks, end with 0x2000054B", "person"],
        ["elevated unknown elevating hook",     own "no marks",                 "person"],
        ["elevated on no-folder",               own "no marks",                 "person setting folder"],
        ["elevated on no-folder elevating",     own "no marks, end with 0x20000003", "person setting folder"],
        ["elevated on no-folder elevating hook", own "no marks",                "person setting folder"],
        ["elevated copy-S-person",              persons "marks",                "person folder"],
        ["elevated copy-S-person on",           persons "marks",                "person folder"],
        ["elevated copy-S-mine unknown",        "HKEY_USERS\S-mine, folder of S-mine, marks", "person folder"],
        ["elevated copy-S-person unknown",      own "no marks, message 2 for 1355, end with 0x2000054B", "person"],
        ["elevated copy-S-mine unknown nameless", own "no marks, message 2 for 1355, end with 0x2000054B", "person"],
        ["elevated copy-S-person no-folder",    own "no marks, message 2 for 3, end with 0x20000003", "person folder"],
        ["elevated copy-S-mine",                own "no marks, message 7 for 0, end with 0x1", "person"],
        ["copy-S-person",                       persons "marks",                "person folder"],
        ["elevated copy-S-third",               own "no marks, message 7 for 0, end with 0x1", "person"],
    ]
    for row in rows {
        try
            answer := T_Decide(row[1], &asked)
        catch OSError as e {
            Eq("no answer, error " e.Number, row[2], "answer for '" row[1] "'")
            continue
        }
        got := answer.root ", " (answer.folder == "" ? "own folder" : answer.folder) ", " (answer.persons ? "marks" : "no marks")
            . (answer.say ? ", message " answer.say " for " answer.error : "") (answer.exit == "" ? "" : ", end with " Format("0x{:X}", answer.exit))
        Eq(got, row[2], "answer for '" row[1] "'")
        Eq(answer.adminRoot, answer.root, "place of the setting itself for '" row[1] "'")
        Eq(asked, row[3], "asked for '" row[1] "'")
    }
    ; A copy's own setting that cannot be read is off, the person's is an error. Which question goes where stands in the source.
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "ownSetting: (_, root) => ReadRegistryRunAsAdmin(root), setting: (_, root) => RunAsAdminIn(root)"), "the two questions about the setting")
}
Test_ProtectedCopyIsKnownByItsPath() {
    programs := (*) => "C:\Program Files", top := "C:\Program Files\minimize-to-tray-protected\"
    Eq(ProtectedCopyOf(top "S-1-5-21-1-2\minimize-to-tray.exe", true, programs), "S-1-5-21-1-2", "a protected copy")
    Eq(ProtectedCopyOf(StrLower(top) "S-1-5-21-1-2\Minimize-To-Tray.EXE", true, programs), "S-1-5-21-1-2", "the same, written otherwise")
    for path in ["D:\Program Files\minimize-to-tray-protected\S-1-5-21-1-2\minimize-to-tray.exe"
               , "C:\Program Files\x\minimize-to-tray-protected\S-1-5-21-1-2\minimize-to-tray.exe"
               , top "S-1-5-21-1-2\data\minimize-to-tray.exe", top "Ann\minimize-to-tray.exe", top "S-1-5-21-1-2\new-7.exe", top "minimize-to-tray.exe"]
        Eq(ProtectedCopyOf(path, true, programs), "", "not a protected copy: " path)
    Eq(ProtectedCopyOf(top "S-1-5-21-1-2\minimize-to-tray.exe", false, programs), "", "a script at that place")
    Eq(ProtectedCopyOf("C:\Users\a\AppData\Local\minimize-to-tray\current\minimize-to-tray.exe", true, (*) => T_Fails(5)), "", "an installed copy, which does not ask for the folder")
    Eq(ProgramFilesFolder(), RegRead("HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion", "ProgramFilesDir"), "Program Files")
}
Test_SettingsAreReadWhereTheAnswerSays() {
    ; Everything below a key of this row's own.
    global whose
    was := whose.root, place := "\Software\mtt-test-" ProcessExist()
    mine := "HKEY_CURRENT_USER" place, persons := "HKEY_USERS\" UserSid() place
    try {
        for which in ["app", "run", "theme"] {
            RegWrite("here " which, "REG_SZ", SettingsKey(which, mine), "mtt-test")
            Eq(RegRead(SettingsKey(which, persons), "mtt-test", "nothing"), "here " which, "read through HKEY_USERS: " which)
        }
        whose.root := persons
        RegWrite("dark", "REG_SZ", SettingsKey("app", mine), "Theme")
        RegWrite(1, "REG_DWORD", SettingsKey("app", mine), "RunAsAdmin")
        Eq(ReadRegistryTheme() " " ReadRegistryRunAsAdmin(), "dark 1", "theme and Run as Administrator")
        for value, theme in Map(0, "dark", 1, "light") {
            RegWrite(value, "REG_DWORD", SettingsKey("theme", mine), "AppsUseLightTheme")
            Eq(ReadWindowsAppsTheme(), theme, "Windows' own theme for " value)
        }
        RegWrite(0, "REG_DWORD", SettingsKey("app", mine), "RunAsAdmin")
        Eq(ReadRegistryRunAsAdmin(), 0, "Run as Administrator, off")
        RegDelete(SettingsKey("app", mine), "RunAsAdmin")
        Eq(ReadRegistryRunAsAdmin(), 0, "Run as Administrator, without a value")
    } finally {
        whose.root := was
        RegDeleteKey(mine)
    }
}
T_KeyRights(key, list) {
    ; Gives a key below HKEY_CURRENT_USER this list of rights, in Windows' notation (SDDL).
    if (!DllCall("advapi32\ConvertStringSecurityDescriptorToSecurityDescriptorW", "Str", list, "UInt", 1, "Ptr*", &descriptor := 0, "Ptr", 0))
        throw OSError()
    code := DllCall("advapi32\RegOpenKeyExW", "Ptr", -0x7FFFFFFF, "Str", key, "UInt", 0, "UInt", 0x40000, "Ptr*", &handle := 0, "Int")    ; HKEY_CURRENT_USER, WRITE_DAC
    if (!code) {
        code := DllCall("advapi32\RegSetKeySecurity", "Ptr", handle, "UInt", 4, "Ptr", descriptor, "Int")      ; DACL_SECURITY_INFORMATION
        DllCall("advapi32\RegCloseKey", "Ptr", handle)
    }
    DllCall("LocalFree", "Ptr", descriptor)
    if (code)
        throw OSError(code)
}
T_AskedIn(root, ask := RunAsAdminIn) {
    try return ask(root)
    catch OSError as e
        return "error " e.Number
}
Test_SettingThatCannotBeReadIsNotOff() {
    ; Everything below a key of this row's own.
    place := "Software\mtt-test-closed-" ProcessExist(), root := "HKEY_CURRENT_USER\" place
    key := SettingsKey("app", root), open := false
    Eq(T_AskedIn(root), 0, "no key at all")
    Eq(T_AskedIn("HKEY_USERS\S-1-5-21-1-2-3-4"), 0, "an account whose registry is not loaded")
    try {
        RegWrite("dark", "REG_SZ", key, "Theme")
        Eq(T_AskedIn(root), 0, "a key without the value")
        for value in [0, 1] {
            RegWrite(value, "REG_DWORD", key, "RunAsAdmin")
            Eq(T_AskedIn(root), value, "the value " value)
        }
        T_KeyRights(StrReplace(key, "HKEY_CURRENT_USER\"), "D:(D;;KR;;;WD)(A;;KA;;;WD)"), open := true     ; nobody may read it
        Eq(T_AskedIn(root), "error 5", "a key that nobody may read")
        Eq(T_AskedIn(root, ReadRegistryRunAsAdmin), 0, "the same, for a copy's own settings")
    } finally {
        if (open)
            T_KeyRights(StrReplace(key, "HKEY_CURRENT_USER\"), "D:(A;;KA;;;WD)")
        RegDeleteKey(root)
    }
}
Test_OnePlaceKnowsTheUsersRegistry() {
    ; The suite cannot see the writes, which only the compiled app makes, so look in the source.
    named := 0, elsewhere := ""
    Loop Parse FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`n", "`r" {
        line := RegExReplace(A_LoopField, "(^|\s);.*$")
        named += RegExMatch(line, "HKEY_CURRENT_USER|HKCU") ? 1 : 0
        if (RegExMatch(line, "Reg(Read|Write|Delete|DeleteKey)\(") && !InStr(line, "SettingsKey(") && !InStr(line, "HKEY_LOCAL_MACHINE"))
            elsewhere .= "line " A_Index " "
        if (InStr(line, "RegWrite(runAsAdminState"))
            Check(InStr(line, 'SettingsKey("app", whose.adminRoot)'), "Run as Administrator is written elsewhere in line " A_Index)
    }
    Eq(named, 1, "lines that name the user's part of the registry")
    Eq(elsewhere, "", "settings used without SettingsKey()")
}
T_FolderFor(profile) {
    try return LocalFolderOf("S", (*) => profile)
    catch OSError as e
        return "error " e.Number
}
Test_PersonsFolderIsTheOneWindowsNames() {
    global whose
    id := Buffer(16)
    DllCall("ole32\CLSIDFromString", "Str", "{F1B32785-6FBA-4FCF-9D55-7B8E7F157091}", "Ptr", id, "HRESULT")    ; FOLDERID_LocalAppData
    DllCall("shell32\SHGetKnownFolderPath", "Ptr", id, "UInt", 0, "Ptr", 0, "Ptr*", &text := 0, "HRESULT")
    named := StrGet(text, "UTF-16")
    DllCall("ole32\CoTaskMemFree", "Ptr", text)
    Check(EnvGet("LOCALAPPDATA") != named, "test setup: the variable names the same folder")
    Eq(StrLower(LocalFolderOf(UserSid())), StrLower(named), "folder by the list of profiles")
    code := 0
    try LocalFolderOf("S-1-5-21-1-2-3-4")
    catch OSError as e
        code := e.Number
    Eq(code, 2, "error for an account without a profile")
    home := StrReplace(named, "\AppData\Local")
    Check(home != named && SubStr(home, 1, 2) = SubStr(A_WinDir, 1, 2), "test setup: the profile is not on Windows' own drive")
    for profile in [home, home "\", "%SystemDrive%" SubStr(home, 3), "%SystemDrive%" SubStr(home, 3) "\"]
        Eq(T_FolderFor(profile), named, "folder for the profile " profile)
    try {
        whose.folder := T_SANDBOX "\person"
        ResolveAppDataPaths()
        Eq(HIDDEN_STATE_FILE, T_SANDBOX "\person\bilbospocketses\minimize-to-tray\hidden.json", "list of hidden windows of the person")
    } finally {
        whose.folder := ""
        ResolveAppDataPaths()
    }
    Eq(HIDDEN_STATE_FILE, T_SANDBOX "\bilbospocketses\minimize-to-tray\hidden.json", "list of hidden windows of this account")
}
Test_SettingOfAnotherAccountMakesNoMarks() {
    ; Elevated with somebody else's password, whose own setting is on. The person's is off.
    global whose, runAsAdminState
    was := whose
    w := Victim("plain", 100, 100, "mtt hidden for a person with the setting off")[1]
    try {
        whose := T_Decide("elevated own-on"), runAsAdminState := 1
        HideAndStash(w)
        NoTrace("after the hide")
        T_NewStart()
        OnRescueCancel()
        Eq(Tracked(), 1, "tracked windows after the next start")
        NoTrace("after the next start")
        SetRunAsAdmin(1)        ; as when the start with normal rights fails
        NoTrace("with the setting on again")
    } finally {
        whose := was
    }

    NoTrace(moment) {
        Eq(Visible(w) " " T_Marks(w) " " T_Words() " " T_Prop(scriptGuiHwnd, "HandOver.v1"), "0 none 0 0", "visible, marks, records with the word and number " moment)
    }
}
Test_SettingIsTurnedOnForThePerson() {
    global whose
    was := whose
    w := Victim("plain", 100, 100, "mtt hidden before the person's setting is on")[1]
    try {
        whose := T_Decide("elevated")
        HideAndStash(w)
        Eq(TakePersonsSetting(FindPerson(), true), true, "the setting can be turned on")
        Eq(whose.adminRoot, "HKEY_USERS\" UserSid(), "place of the setting")
        Eq(whose.root ", '" whose.folder "'", "HKEY_CURRENT_USER, ''", "place of the other settings, and folder")
        SetRunAsAdmin(1)
        Eq(T_Marks(w), "mark and holder", "marks on the window in the tray")
    } finally {
        whose := was
    }
}
Test_SettingStaysOffWithoutThePerson() {
    global whose
    was := whose, said := ""
    try {
        whose := T_Decide("elevated")
        SetTimer(CloseMessage, 50)
        Eq(TakePersonsSetting({ sid: "", error: 1355 }, true), false, "the setting can be turned on")
        SetTimer(CloseMessage, 0)
        Eq(whose.adminRoot " " whose.persons, "HKEY_CURRENT_USER 0", "place of the setting, and whether it is the person's")
        Check(InStr(said, AdminText("off again", 1355)), "message: " said)
    } finally {
        SetTimer(CloseMessage, 0)
        whose := was
    }

    CloseMessage() {
        if (box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())) {
            said := WinGetText(box)
            WinClose(box)
        }
    }
}
Test_TextsAboutTheAdministratorCopy() {
    reason := RegExReplace(OSError(5).Message, "^\(5\) ")
    Check(reason != "" && reason != OSError(5).Message, "test setup: Windows' text for error 5: " OSError(5).Message)
    for which, text in Map(1, "Run as Administrator could not be set up, so minimize-to-tray runs with normal rights. Windows says: "
        , 2, "minimize-to-tray could not set up its administrator copy and has not started. Please start it again. Windows says: "
        , "off again", "Run as Administrator could not be set up and is off again. Windows says: ")
        Eq(AdminText(which, 5), text RTrim(reason, " `r`n"), "message " which)
    Eq(AdminText(7), "This administrator copy belongs to another Windows account. Please start your own minimize-to-tray.", "message 7")
}
; Rows for the protected copy: a folder of this suite's own stands for Program Files, and this account
; for Administrators. The real rights need an elevated program (a probe of its own).
T_Sid() => "S-1-5-21-1-2-3-1001"
T_Place(programs) => programs "\minimize-to-tray-protected\" T_Sid()
T_Programs(name) {
    DirCreate(T_SANDBOX "\" name)
    return RealPath(T_SANDBOX "\" name)
}
T_OwnRights(sid) {
    own := UserSid()
    return { owner: own
           , top:    "O:" own "D:P(A;;FA;;;" own ")(A;;0x1200a9;;;BU)"
           , person: "O:" own "D:P(A;OICI;FA;;;" own ")(A;OICI;0x1200a9;;;BU)"
           , data:   "O:" own "D:" }
}
T_WriteCopy(programs, me, rename := RenameFile) {
    answer := WriteProtectedCopy(T_Sid(), me, (*) => programs, T_OwnRights, rename)
    return answer.error " " answer.step
}
T_IsMine(programs, me) => ProtectedCopyIsMine(T_Sid(), me, (*) => programs) ? "mine" : "not mine"
T_File(path, content) {
    try FileDelete(path)
    FileAppend(content, path, "UTF-8-RAW")
    return path
}
T_SameFile(a, b) => SameBytes(FileRead(a, "RAW"), FileRead(b, "RAW")) ? "the same" : "different"
T_Names(folder) {
    ; In the order of the alphabet, with this process's number as "pid".
    names := ""
    Loop Files folder "\*", "FD"
        names .= (names == "" ? "" : "`n") StrReplace(A_LoopFileName, ProcessExist(), "pid")
    return StrReplace(Sort(names), "`n", " ")
}
T_Junction(link, target) {
    RunWait(A_ComSpec ' /c mklink /J "' link '" "' target '"', , "Hide")
    Check(DirExist(link) && RealPath(link) = target, "test setup: no link at " link)
}
T_SddlOf(descriptor) {
    if (!DllCall("advapi32\ConvertSecurityDescriptorToStringSecurityDescriptorW", "Ptr", descriptor, "UInt", 1, "UInt", 5, "Ptr*", &text := 0, "Ptr", 0))   ; owner and list
        throw OSError()
    said := StrGet(text, "UTF-16")
    DllCall("LocalFree", "Ptr", text), DllCall("LocalFree", "Ptr", descriptor)
    return RegExReplace(said, "D:(P?)AI", "D:$1")       ; AI says only that Windows worked the list out
}
T_AsWindowsSays(list) {
    if (!DllCall("advapi32\ConvertStringSecurityDescriptorToSecurityDescriptorW", "Str", list, "UInt", 1, "Ptr*", &descriptor := 0, "Ptr", 0))
        throw OSError()
    return T_SddlOf(descriptor)
}
T_RightsAt(path) {
    if (code := DllCall("advapi32\GetNamedSecurityInfoW", "Str", path, "Int", 1, "UInt", 5, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr*", &descriptor := 0, "UInt"))
        throw OSError(code)
    return T_SddlOf(descriptor)
}
T_RemovalHasEnded() => ComObjGet("winmgmts:").ExecQuery("Select ProcessId from Win32_Process where Name='cmd.exe' and ParentProcessId=" ProcessExist()).Count == 0
Test_RightsOfTheProtectedCopy() {
    sid := UserSid(), rights := ProtectedRights(sid)
    Eq(rights.owner, "S-1-5-32-544", "owner of new files")
    Eq(T_AsWindowsSays(rights.top), "O:BAD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;0x1200a9;;;BU)", "the folder of all protected copies")
    Eq(T_AsWindowsSays(rights.person), T_AsWindowsSays("O:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200a9;;;" sid ")"), "the person's folder")
    Check(!InStr(rights.person, "BU") && !InStr(rights.person, "WD"), "other people have rights in the person's folder: " rights.person)
    Eq(T_AsWindowsSays(rights.data), "O:BAD:", "data, which has no list of its own")
}
Test_FolderGetsExactlyItsRights() {
    programs := T_Programs("rights"), own := UserSid(), rights := T_OwnRights("")
    inside(flags) => T_AsWindowsSays("O:" own "D:(A;" flags "ID;FA;;;" own ")(A;" flags "ID;0x1200a9;;;BU)")
    try {
        for how in ["new", "there with wider rights"] {
            top := programs "\" how, place := top "\person", data := place "\data", rightsFile := place "\file.txt"
            if (how != "new") {
                for folder in [top, place, data]
                    MakeFolder(folder, "O:" own "D:P(A;OICI;FA;;;WD)")
                T_File(rightsFile, "there before")
            }
            MakeFolder(top, rights.top), MakeFolder(place, rights.person), MakeFolder(data, rights.data)
            if (how == "new")
                T_File(rightsFile, "new")
            Eq(T_RightsAt(top), T_AsWindowsSays(rights.top), "top folder, " how)
            Eq(T_RightsAt(place), T_AsWindowsSays(rights.person), "person's folder, " how)
            Eq(T_RightsAt(data), inside("OICI"), "data, " how)
            Eq(T_RightsAt(rightsFile), inside(""), "a file, " how)
        }
    } finally {
        DirDelete(programs, true)
    }
}
Test_NormalRightsMakeNoProtectedCopy() {
    ; With the real owner, which only an elevated program may give.
    programs := T_Programs("normal")
    try {
        answer := WriteProtectedCopy(T_Sid(), A_AhkPath, (*) => programs)
        Check(answer.error > 0 && answer.error < 65536, "error: " answer.error)
        Eq(answer.step, "owner", "step")
        code := 0
        try MakeFolder(programs "\top", ProtectedRights(T_Sid()).top)
        catch OSError as e
            code := e.Number
        Check(code, "a folder that belongs to Administrators was made")
        Eq(T_Names(programs), "", "made")
        Eq(T_IsMine(programs, A_AhkPath), "not mine", "the copy that is not there")
    } finally {
        DirDelete(programs, true)
    }
}
Test_LinkInPlaceOfAProtectedFolderIsRefused() {
    programs := T_Programs("links"), target := T_Programs("links' target"), me := T_File(programs "\me.exe", "program")
    top := programs "\minimize-to-tray-protected", place := T_Place(programs), rights := T_OwnRights(T_Sid())
    before := T_RightsAt(target)
    try {
        for link in [top, place, place "\data"] {
            ; The folder above the link as the app makes it. From one with inherited rights the link would have only those, and lose them all.
            if (A_Index > 1)
                MakeFolder(A_Index == 2 ? top : place, A_Index == 2 ? rights.top : rights.person)
            T_Junction(link, target)
            Eq(T_WriteCopy(programs, me), "681 rights", "answer with a link in place of " link)      ; ERROR_STOPPED_ON_SYMLINK
            Eq(T_Names(target), "", "files in the link's target, for " link)
            Eq(T_RightsAt(target), before, "rights of the link's target, for " link)
            DirDelete(link)
        }
        DirDelete(top, true)
        T_File(top, "a file")
        Eq(T_WriteCopy(programs, me), "267 rights", "answer with a file in place of the folder")     ; ERROR_DIRECTORY
    } finally {
        DirDelete(programs, true), DirDelete(target, true)
    }
}
Test_ProtectedCopyIsWritten() {
    ; Spaces, a small a with two dots, and a percent sign, in both paths.
    programs := T_Programs("a b " Chr(0xE4) " 50% c"), place := T_Place(programs)
    first := T_File(programs "\first " Chr(0xE4) " 7%.exe", "first program"), second := T_File(programs "\second.exe", "the second program")
    try {
        Eq(T_WriteCopy(programs, first), "0 ", "answer for a new copy")
        Eq(T_Names(place), "data minimize-to-tray.exe source.txt", "files of a new copy")
        Eq(T_SameFile(place "\minimize-to-tray.exe", first), "the same", "program of a new copy")
        Eq(FileRead(place "\source.txt", "UTF-8"), first, "source.txt")
        Eq(FileGetSize(place "\source.txt"), StrPut(first, "UTF-8") - 1, "size of source.txt")
        Eq(T_IsMine(programs, first), "mine", "a new copy")
        Eq(T_WriteCopy(programs, second), "0 ", "answer over an existing copy")
        Eq(T_Names(place), "data minimize-to-tray.exe old-pid.exe source.txt", "files after that")
        Eq(T_SameFile(place "\minimize-to-tray.exe", second), "the same", "program after that")
        Eq(T_IsMine(programs, second) ", " T_IsMine(programs, first), "mine, not mine", "second and first program after that")
    } finally {
        DirDelete(programs, true)
    }
}
Test_ProtectedCopyIsReplacedWhileItRuns() {
    programs := T_Programs("running"), place := T_Place(programs), exe := place "\minimize-to-tray.exe"
    second := T_File(programs "\second.exe", "the second program"), old := place "\old-" ProcessExist() ".exe"
    try {
        Eq(T_WriteCopy(programs, A_AhkPath), "0 ", "test setup: the first copy")
        w := VictimOf(exe, "plain", 100, 100, ["mtt protected copy that runs"])[1]
        Eq(T_WriteCopy(programs, second), "0 ", "answer while the old copy runs")
        Eq(T_SameFile(exe, second), "the same", "program in its place")
        Check(DllCall("IsWindow", "Ptr", w), "the old copy does not run any more")
        DeleteLeftOverFiles(T_Sid(), (*) => programs)
        Eq(T_Names(place), "data minimize-to-tray.exe old-pid.exe source.txt", "files while the old copy runs")
        pid := WinGetPID(w)
        ProcessClose(pid), ProcessWaitClose(pid, 60)
        T_Wait(() => (DeleteLeftOverFiles(T_Sid(), (*) => programs), !FileExist(old)), "the old program is not deleted after its end")
    } finally {
        for pid in T_Pids
            ProcessClose(pid), ProcessWaitClose(pid, 60)
        DirDelete(programs, true)
    }
}
Test_OldProtectedCopyComesBack() {
    programs := T_Programs("comes back"), place := T_Place(programs), exe := place "\minimize-to-tray.exe", refused := exe
    first := T_File(programs "\first.exe", "first program"), second := T_File(programs "\second.exe", "the second program")
    Rename(from, to, replace) {
        if (to = refused && InStr(from, "\new-"))
            throw OSError(32)
        RenameFile(from, to, replace)
    }
    try {
        Eq(T_WriteCopy(programs, first), "0 ", "test setup: the first copy")
        Eq(T_WriteCopy(programs, second, Rename), "32 exchange", "answer when the new program does not get the name")
        Eq(T_Names(place), "data minimize-to-tray.exe source.txt", "files after that")
        Eq(T_SameFile(exe, first), "the same", "program after that")
        Eq(T_IsMine(programs, first), "mine", "the first program after that")
        refused := place "\source.txt"
        Eq(T_WriteCopy(programs, second, Rename), "32 source", "answer when source.txt does not get the name")
        Eq(T_Names(place), "data minimize-to-tray.exe old-pid.exe source.txt", "files after that one")
        Eq(T_IsMine(programs, first) ", " T_IsMine(programs, second), "not mine, not mine", "both programs after that one")
    } finally {
        DirDelete(programs, true)
    }
}
Test_ProtectedCopyIsMineOrNot() {
    programs := T_Programs("mine"), place := T_Place(programs), folder := programs "\real folder", link := programs "\link"
    DirCreate(folder)
    me := T_File(folder "\me.exe", "my program"), twin := T_File(folder "\twin.exe", "my program")
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        T_Junction(link, folder)
        Eq(T_IsMine(programs, me), "mine", "the program itself")
        Eq(T_IsMine(programs, StrUpper(me)), "mine", "the same path in capitals")
        Eq(T_IsMine(programs, link "\me.exe"), "mine", "the same file through a link")
        Eq(T_IsMine(programs, twin), "not mine", "another program with the same bytes")
        T_File(me, "my progrbm")
        Eq(T_IsMine(programs, me), "not mine", "one letter different")
        T_File(me, "my program.")
        Eq(T_IsMine(programs, me), "not mine", "one letter more")
        T_File(me, "my program")
        Eq(T_IsMine(programs, me), "mine", "test setup: as before")
        T_File(place "\source.txt", "")
        Eq(T_IsMine(programs, me), "not mine", "an empty source.txt")
        FileDelete(place "\source.txt")
        Eq(T_IsMine(programs, me), "not mine", "no source.txt")
        T_File(place "\source.txt", me)
        Eq(T_IsMine(programs, me), "mine", "test setup: with source.txt again")
        FileDelete(place "\minimize-to-tray.exe")
        Eq(T_IsMine(programs, me), "not mine", "no program")
    } finally {
        try DirDelete(link)
        DirDelete(programs, true)
    }
}
Test_LeftOverFilesAreDeleted() {
    programs := T_Programs("left over"), place := T_Place(programs)
    DirCreate(place "\data")
    for name in ["new-1.exe", "new-1.txt", "old-2.exe", "old-2-3.exe", "old-4.exe", "renew-5.exe", "minimize-to-tray.exe", "source.txt", "data\old-6.log"]
        T_File(place "\" name, name)
    T_File(place "\new-" ProcessExist() ".exe", "its writer still runs")
    held := FileOpen(place "\old-4.exe", "r -rwd")
    try {
        DeleteLeftOverFiles(T_Sid(), (*) => programs)
        Eq(T_Names(place), "data minimize-to-tray.exe new-pid.exe old-4.exe renew-5.exe source.txt", "files while one is in use")
        Eq(T_Names(place "\data"), "old-6.log", "files in data")
        held.Close()
        T_Wait(() => (DeleteLeftOverFiles(T_Sid(), (*) => programs), !FileExist(place "\old-4.exe")), "a file that is free again is not deleted")
    } finally {
        held.Close()
        DirDelete(programs, true)
    }
}
Test_ProtectedCopyIsRemoved() {
    ; One file is held open until everything else is gone, so the first try cannot be enough.
    programs := T_Programs("removed " Chr(0xE4)), place := T_Place(programs), me := T_File(programs "\me.exe", "program")
    held := ""
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        T_File(place "\data\held.log", "held")
        held := FileOpen(place "\data\held.log", "r -rwd")
        Eq(RemoveProtectedCopy(T_Sid(), (*) => programs), 0, "answer")
        T_Wait(() => !FileExist(place "\minimize-to-tray.exe"), "the program is not removed")
        Check(DirExist(place), "test setup: the folder is gone while a file in it is open")
        held.Close()
        T_Wait(() => !DirExist(place), "the folder is still there after its last file is free")
        T_Wait(T_RemovalHasEnded, "test setup: the removal has not ended")
        Eq(T_Names(programs), "me.exe", "left in the folder above")
    } finally {
        if (IsObject(held))
            held.Close()
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
        DirDelete(programs, true)
    }
}
Test_RemovalLeavesOtherFilesAlone() {
    ; Somebody else's folder beside it, and what a link in it leads to.
    programs := T_Programs("neighbors"), place := T_Place(programs), me := T_File(programs "\me.exe", "program"), target := T_Programs("neighbors' target")
    neighbor := programs "\minimize-to-tray-protected\S-1-5-21-1-2-3-1002"
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        DirCreate(neighbor), T_File(neighbor "\source.txt", "somebody else's")
        DirCreate(target "\below"), T_File(target "\kept.txt", "kept"), T_File(target "\below\kept too.txt", "kept")
        T_Junction(place "\data\link", target)
        Eq(RemoveProtectedCopy(T_Sid(), (*) => programs), 0, "answer")
        T_Wait(() => !DirExist(place), "the folder is still there")
        T_Wait(T_RemovalHasEnded, "test setup: the removal has not ended")
        Eq(T_Names(neighbor), "source.txt", "files in somebody else's folder")
        Eq(T_Names(target) ", " T_Names(target "\below"), "below kept.txt, kept too.txt", "files that a link in the folder leads to")
        T_Junction(place, target)
        Eq(RemoveProtectedCopy(T_Sid(), (*) => programs), 0, "answer with a link in place of the folder")
        T_Wait(() => !DirExist(place), "the link in place of the folder is still there")
        T_Wait(T_RemovalHasEnded, "test setup: the second removal has not ended")
        Eq(T_Names(target) ", " T_Names(target "\below"), "below kept.txt, kept too.txt", "files that a link in place of the folder leads to")
    } finally {
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
        try DirDelete(place "\data\link")
        try DirDelete(place)            ; only a link or an empty folder: what it leads to stays
        DirDelete(programs, true), DirDelete(target, true)
    }
}
Test_RemovalTakesOnlyASid() {
    programs := T_Programs("no sid")
    try {
        DirCreate(programs "\minimize-to-tray-protected\Users")
        for sid in ["", "Users", ".", "S-1-5-21-1\..\Users", 'S-1-5-21-1" & rd "Users']
            Eq(RemoveProtectedCopy(sid, (*) => programs), 1337, "answer for '" sid "'")       ; ERROR_INVALID_SID
        Eq(RemoveProtectedCopy(T_Sid(), (*) => programs " %TEMP%"), 123, "answer for a path that cmd would change")     ; ERROR_INVALID_NAME
        Eq(RemoveProtectedCopy(T_Sid(), (*) => T_Fails(5)), 5, "answer when Windows does not name Program Files")
        T_Wait(T_RemovalHasEnded, "test setup: a removal runs")
        Eq(T_Names(programs "\minimize-to-tray-protected"), "Users", "folders left")
    } finally {
        T_Wait(T_RemovalHasEnded, "test setup: a removal still runs")
        DirDelete(programs, true)
    }
}
; Rows for a removal that still tries while the next copy is made: a file in the folder is held, so the first tries cannot be enough.
T_StartRemoval(programs) {
    ; Returns once a try has taken the program away.
    exe := T_Place(programs) "\minimize-to-tray.exe"
    Eq(RemoveProtectedCopy(T_Sid(), (*) => programs), 0, "answer of the removal")
    T_Wait(() => !FileExist(exe), "the program is not removed")
}
Test_RemovalNeverTouchesALaterCopy() {
    ; The file is free again in the middle of the making: the new program is there, its text not yet.
    programs := T_Programs("later copy"), place := T_Place(programs), me := T_File(programs "\me.exe", "program")
    held := "", moment := "not reached"
    Look(from, to, replace) {
        if (moment == "not reached" && to = place "\source.txt") {
            held.Close()
            Sleep(2500)             ; the removal tries once a second
            moment := T_Names(place)
        }
        RenameFile(from, to, replace)
    }
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        T_File(place "\data\held.log", "held"), held := FileOpen(place "\data\held.log", "r -rwd")
        T_StartRemoval(programs)
        Eq(T_WriteCopy(programs, me, Look), "0 ", "answer for the next copy")
        Eq(moment, "data minimize-to-tray.exe new-pid.txt", "files in the middle of the making, after more tries of the removal")
        T_Wait(T_RemovalHasEnded, "the removal has not ended")
        Eq(T_Names(place), "data minimize-to-tray.exe source.txt", "files of the next copy after the end of the removal")
        Eq(T_IsMine(programs, me), "mine", "the next copy after the end of the removal")
        Eq(T_Names(programs "\minimize-to-tray-protected"), T_Sid(), "beside it")
    } finally {
        if (IsObject(held))
            held.Close()
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
        DirDelete(programs, true)
    }
}
Test_RemovalGoesOnWhenTheNextCopyFails() {
    ; What was to go goes, with what the making has left, although a file is held for some more seconds.
    programs := T_Programs("next copy fails"), place := T_Place(programs), me := T_File(programs "\me.exe", "program"), held := ""
    Refuse(from, to, replace) {
        if (to = place "\source.txt")
            throw OSError(32)
        RenameFile(from, to, replace)
    }
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        T_File(place "\data\held.log", "held"), held := FileOpen(place "\data\held.log", "r -rwd")
        T_StartRemoval(programs)
        Eq(T_WriteCopy(programs, me, Refuse), "32 source", "answer for the next copy")
        Sleep(2500)
        Check(DirExist(place), "test setup: the folder is gone while a file in it is open")
        held.Close()
        T_Wait(() => !DirExist(place), "the folder is still there after its last file is free")
        T_Wait(T_RemovalHasEnded, "test setup: the removal has not ended")
        Eq(T_Names(programs), "me.exe", "left in the folder above")
    } finally {
        if (IsObject(held))
            held.Close()
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
        DirDelete(programs, true)
    }
}
Test_LastChoiceOfSeveralCounts() {
    ; off: a removal starts. on: the copy is made anew. All of it while the first removal still tries.
    programs := T_Programs("several choices"), place := T_Place(programs), me := T_File(programs "\me.exe", "program"), held := ""
    try {
        for choices in ["off off", "off on", "off on off", "off on off on"] {
            Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy, " choices)
            T_File(place "\data\held.log", "held"), held := FileOpen(place "\data\held.log", "r -rwd")
            for choice in StrSplit(choices, " ") {
                if (choice == "off")
                    T_StartRemoval(programs)
                else
                    Eq(T_WriteCopy(programs, me), "0 ", "answer for the next copy, " choices)
            }
            held.Close()
            T_Wait(T_RemovalHasEnded, "a removal has not ended, " choices)
            Eq(T_IsMine(programs, me) ", " T_Names(place), SubStr(choices, -2) == "on" ? "mine, data minimize-to-tray.exe source.txt" : "not mine, ", "the copy after " choices)
            Eq(T_Names(programs), SubStr(choices, -2) == "on" ? "me.exe minimize-to-tray-protected" : "me.exe", "the folder above after " choices)
            try DirDelete(programs "\minimize-to-tray-protected", true)
        }
    } finally {
        if (IsObject(held))
            held.Close()
        T_Wait(T_RemovalHasEnded, "test setup: a removal still runs")
        DirDelete(programs, true)
    }
}
Test_CopyThatIsToGoIsNotMine() {
    ; Its two files can be read, but not be deleted yet. Whoever turns the setting on now has to make the copy anew.
    programs := T_Programs("to go"), place := T_Place(programs), me := T_File(programs "\me.exe", "program"), held := []
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        for name in ["minimize-to-tray.exe", "source.txt"]
            held.Push(FileOpen(place "\" name, "r -wd"))
        Eq(T_IsMine(programs, me), "mine", "test setup: the copy while its files are held")
        Eq(RemoveProtectedCopy(T_Sid(), (*) => programs), 0, "answer of the removal")
        Eq(T_IsMine(programs, me), "not mine", "the copy while it is to go")
        Eq(FileExist(place ".leaving") ? T_RightsAt(place ".leaving") : "not there", T_AsWindowsSays("O:" UserSid() "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;OW)"), "owner and list of the file that the removal opens")
        T_Wait(() => !DirExist(place "\data"), "test setup: the removal does not try")
        Eq(T_Names(place), "minimize-to-tray.exe source.txt", "test setup: files that are held")
        for opened in held
            opened.Close()
        T_Wait(() => !DirExist(place), "the folder is still there after its last file is free")
    } finally {
        for opened in held
            opened.Close()
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
        DirDelete(programs, true)
    }
}
Test_SettingThatIsOnAgainStopsTheRemoval() {
    ; The end of a protected copy reads the setting as off, and somebody turns it on before the removal starts.
    if (!T_NormalRights())
        return
    pair := T_AsProtected("on again"), reads := 0
    TurnedOn() {
        if (reads++)
            RegWrite(1, "REG_DWORD", SettingsKey("app", T_KEY()), "RunAsAdmin")
        return T_KEY()
    }
    try {
        T_Setting(0), T_File(pair.place ".logon", "")
        whose.DefineProp("adminRoot", { get: (*) => TurnedOn() })
        T_Exit("Close")
        Check(reads > 1, "the setting was read " reads " times")
        T_Wait(T_RemovalHasEnded, "a removal still runs")
        Eq(T_Names(pair.place), "data minimize-to-tray.exe source.txt", "files of the copy")
        Eq(T_Names(pair.programs "\minimize-to-tray-protected"), T_Sid(), "beside it")
        ; The file of the next logon goes with its task at the two other places, too.
        whose.DefineProp("adminRoot", { value: T_KEY() })
        for way in [["a start", () => GoOnHere("run")], ["the setting is turned on in its menu", () => HandleRunAsAdminToggle(1, (*) => 0, true)]] {
            T_File(pair.place ".logon", "")
            way[2].Call()
            Eq(FileExist(pair.place ".logon"), "", "the file of the next logon after " way[1])
        }
    } finally {
        whose.DefineProp("adminRoot", { value: T_KEY() })
        SetRunAsAdmin(0)
        T_Wait(T_RemovalHasEnded, "test setup: a removal still runs")
        try RegDeleteKey(T_KEY())
    }
}
Test_TaskForTheNextLogonNeedsItsFile() {
    ; The line of the task, with this account's rights. A task of that name is not there, so there is none to delete.
    programs := T_Programs("next logon"), place := T_Place(programs), me := T_File(programs "\me.exe", "program")
    action := RemovalTask(T_Sid(), (*) => programs).Actions.Item[1], line := '"' action.Path '" ' action.Arguments
    try {
        Eq(T_WriteCopy(programs, me), "0 ", "test setup: the copy")
        T_File(place ".logon", "")
        Eq(T_WriteCopy(programs, me), "0 ", "answer for the next copy")
        RunWait(line, , "Hide")
        Eq(T_Names(place), "data minimize-to-tray.exe old-pid.exe source.txt", "files of a copy that was made after the task")
        T_File(place ".logon", "")
        RunWait(line, , "Hide")
        Eq(T_Names(programs), "me.exe", "left when nothing was made after the task")
    } finally {
        DirDelete(programs, true)
    }
}
Test_ErrorNumberIsNeverZero() {
    for e, code in Map(OSError(5), 5, OSError(0), 1359, OSError(0x80070020), 32, OSError(0x80004005), 1359, Error("no number"), 1359
        , Error("(0x80070002) not there"), 2)
        Eq(ErrorNumber(e), code, "number for " Type(e) " " (e.HasProp("Number") ? e.Number : "without one"))
}
; Rows for the hand-over. This process plays one side, with the title and what it is told about itself; the
; other side is a process of its own (victim.ahk, "copy"), whose answers and takings a row makes from here,
; by the properties a real copy would set. A folder of this suite's own stands for Program Files.
T_Pair(name) {
    ; The two paths of a hand-over, with a program at each.
    programs := T_Programs(name), place := T_Place(programs), normal := programs "\normal\minimize-to-tray.exe"
    DirCreate(place "\data"), DirCreate(programs "\normal")
    for path in [normal, place "\minimize-to-tray.exe"]
        FileCopy(A_AhkPath, path)
    T_File(place "\source.txt", normal)
    return { programs: programs, place: place, normal: normal, protected: place "\minimize-to-tray.exe" }
}
T_Play(pair, side) {
    ; side: "normal" or "protected".
    WinSetTitle(pair.%side%, "ahk_id " A_ScriptHwnd)
    whose.programs := (*) => pair.programs
    whose.copyOf := (side = "protected") ? T_Sid() : "", whose.sid := T_Sid(), whose.guarded := (side = "protected")
}
T_PlayNobody() {
    ; Also what a hand-over leaves on this copy when a row ends in the middle of one.
    static title := WinGetTitle("ahk_id " A_ScriptHwnd)
    global handOver := 0, restCopy := 0, T_Exits := -1, T_AtExit := 0
    try RegDeleteKey(T_KEY())       ; the settings that a row had of its own
    for timer in [LookAtNewCopy, LookAtSetting, LookForProtectedCopy]
        SetTimer(timer, 0)
    WinSetTitle(title, "ahk_id " A_ScriptHwnd)
    whose.programs := ProgramFilesFolder, whose.copyOf := "", whose.adminRoot := whose.root
    whose.sid := "", whose.guarded := false, whose.say := 0, whose.error := 0, whose.question := 0, whose.turningOn := 0, whose.lock := 0, whose.source := "", whose.loginLost := false
    RemoveAppProp(scriptGuiHwnd, "Ending")
    UpdateRunAsAdminUI(), ResolveAppDataPaths()
    DropNumber()
    DllCall("SetPropW", "Ptr", scriptGuiHwnd, "Str", MTT_HIDE_HWND_NAME, "Ptr", 1)
    if (A_IconHidden)
        A_IconHidden := false
    Suspend(false)
}
T_Copy(path, program) {
    Run(Format('"{1}" "{2}" copy 0 0 "{3}"', program, T_VICTIM, path), , , &pid)
    T_Pids.Push(pid)
    T_Wait(() => DllCall("GetPropW", "Ptr", StubOf(pid), "Str", "mtt-test-ready", "Ptr"), "test setup: the other copy does not start")
    return { window: WinExist("ahk_class AutoHotkey ahk_pid " pid), stub: StubOf(pid), pid: pid }
}
T_EndCopy(copy) {
    try ProcessClose(copy.pid)
    Check(!ProcessWaitClose(copy.pid, 60), "test setup: the other copy does not end")
    for i, pid in T_Pids {
        if (pid == copy.pid) {
            T_Pids.RemoveAt(i)
            break
        }
    }
}
T_Sent(copy, name) => DllCall("GetPropW", "Ptr", copy.stub, "Str", "mtt-test-" name, "Ptr")
T_Post(name, from) => DllCall("PostMessageW", "Ptr", A_ScriptHwnd, "UInt", MessageNumber(name), "Ptr", from.window, "Ptr", 0)
T_Asks(new) {
    ; The other copy asks this one, which says yes.
    T_Post("HandOver.v1", new)
    return T_Wait(() => T_Prop(scriptGuiHwnd, "GivenTo") == new.window, "no answer for the new copy")
}
T_Takes(copy, windows*) {
    ; The other copy has these windows in its tray now.
    T_SetProp(copy.stub, "HandOver.v1", 4711)
    for hwnd in windows
        T_SetProp(hwnd, "Holder", 4711)
}
T_HasHidden(copy, windows*) {
    ; The other copy has hidden these windows, as one with the setting on.
    T_SetProp(copy.stub, "HandOver.v1", 4711)
    for hwnd in windows {
        WinHide(hwnd)
        T_SetProp(hwnd, "Holder", 4711), T_SetProp(hwnd, "Hidden", 20260102030405)
    }
}
T_Records(windows*) {
    ; What a normal copy with the setting on writes about them.
    entries := []
    for hwnd in windows {
        entry := EntryFromWindow(hwnd)
        entry.marked := 1, entry.title := "as that copy wrote it"
        entries.Push(entry)
    }
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(entries)), "test setup: the file was not written")
}
T_StartBeside(olds*) {
    ; A start of this copy, up to DONE.
    T_Replaces(olds*)
    T_NewStart()
    SayDone()
}
T_Replaces(olds*) {
    ; The first part of a start. The others say yes as soon as they are asked: without an answer the app
    ; would stand in front of its question "Keep waiting?".
    SetTimer(SayYes, 20)
    try {
        ReplaceRunningCopy()
    } finally {
        SetTimer(SayYes, 0)
    }

    SayYes() {
        for old in olds {
            if (T_Sent(old, "HandOver.v1") == A_ScriptHwnd)
                DllCall("SetPropW", "Ptr", old.stub, "Str", "minimize-to-tray.GivenTo", "Ptr", A_ScriptHwnd)
        }
    }
}
T_Icons() {
    ; How many of the tray icons that the app has made for windows in this row are there now.
    count := 0
    Loop nextTrayUid - T_FirstUid
        count += DiagProbeIconExists(scriptGuiHwnd, T_FirstUid + A_Index - 1) ? 1 : 0
    return count
}
T_ShutProcess(pid) {
    ; Nobody may look at the rights of this program any more, as with one of another account. It can
    ; still be waited for and closed.
    process := DllCall("OpenProcess", "UInt", 0x40000, "Int", 0, "UInt", pid, "Ptr")     ; WRITE_DAC
    DllCall("advapi32\ConvertStringSecurityDescriptorToSecurityDescriptorW", "Str", "D:P(A;;0x100001;;;WD)", "UInt", 1, "Ptr*", &list := 0, "Ptr", 0)     ; SYNCHRONIZE, PROCESS_TERMINATE
    good := process && DllCall("advapi32\SetKernelObjectSecurity", "Ptr", process, "UInt", 4, "Ptr", list)      ; DACL_SECURITY_INFORMATION
    DllCall("LocalFree", "Ptr", list), DllCall("CloseHandle", "Ptr", process)
    Check(good && !DllCall("OpenProcess", "UInt", 0x1000, "Int", 0, "UInt", pid, "Ptr"), "test setup: the process can still be looked at")
}
T_Ending(wanted, what) => T_Wait(() => T_Exits >= wanted, what)

Test_NormalCopyHandsItsWindowsOver() {
    global T_Exits
    pair := T_Pair("hand over 1"), T_Play(pair, "normal")
    w := Victim("plain", 100, 100, "mtt handed over 1", "mtt handed over 2", "mtt waiting in the dialog")
    SetRunAsAdmin(1)
    HideAndStash(w[3]), T_NewStart()
    HideAndStash(w[1]), HideAndStash(w[2])
    ShowAbout(), ConfirmExitFromMenu()
    Eq(T_Offered(w) " " Tracked() " " T_Icons(), "3 2 1", "test setup: the dialog, the tray and its icons")
    new := T_Copy(pair.protected, pair.protected)
    if (!T_Asks(new))
        return
    Eq(Tracked() " " T_Icons() " " A_IconHidden " " A_IsSuspended, "0 0 1 1", "tray, icons, own icon hidden and hotkeys off after the answer")
    Eq((IsObject(rescueGui) || IsObject(aboutGui) || IsObject(exitGui)) ? "open" : "closed", "closed", "dialogs after the answer")
    for i, hwnd in w
        Eq(Visible(hwnd) " " T_Marks(hwnd) " " (T_Prop(hwnd, "Kept") ? "kept" : "not kept"), "0 mark and holder not kept", "window " i " after the answer")
    DiagHeartbeat(), Critical(false)
    Eq(T_Icons() " " A_IconHidden, "0 1", "icons and own icon hidden after a heartbeat")
    T_Takes(new, w[1], w[2])
    T_Exits := 0
    T_Post("Done.v1", new)
    T_Ending(1, "this copy does not end after DONE")
    Eq(T_SavedList(), String(w[3]), "records after DONE")
    T_Exit()
    for i, hwnd in [w[1], w[2]]
        Eq(Visible(hwnd) " " T_Prop(hwnd, "Holder"), "0 4711", "window " i " after the end")
    Eq(T_SavedList(), String(w[3]), "records after the end")
}
Test_ProtectedCopyTakesTheWindowsOver() {
    pair := T_Pair("hand over 2"), T_Play(pair, "protected")
    w := Victim("plain", 100, 100, "mtt taken over 1", "mtt taken over 2", "mtt of a copy that is gone")
    old := T_Copy(pair.normal, pair.normal)
    T_HasHidden(old, w*)
    T_SetProp(w[3], "Holder", 4712)
    T_Records(w[1], w[2])
    before := FileRead(HIDDEN_STATE_FILE, "UTF-8")
    T_StartBeside(old)
    T_Wait(() => T_Sent(old, "Done.v1") == A_ScriptHwnd, "the old copy did not get DONE")
    Check(DllCall("IsWindow", "Ptr", old.window), "the old copy was closed")
    Eq(T_Offered(w), "3", "windows in the dialog")
    Eq(Tracked() " " T_Icons(), "2 1", "windows in the tray and icons")
    for i, hwnd in [w[1], w[2]]
        Eq(Visible(hwnd) " " T_Prop(hwnd, "Holder") " " T_Prop(hwnd, "Hidden"), "0 " OwnNumber() " 20260102030405", "window " i ": visible, number, time")
    Eq(FileRead(HIDDEN_STATE_FILE, "UTF-8"), before, "the list, which a protected copy does not write")
}
Test_ProtectedCopyKeepsWhatANormalOneCannotShow() {
    ; Both windows belong to one program name, so they have one icon.
    if (!T_NormalRights())
        return
    pair := T_Pair("hand over 3"), T_Play(pair, "protected")
    whose.adminRoot := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
    try {
        T_Setting(1)
        free := Victim("plain", 100, 100, "mtt a normal one can show")[1], shut := Victim("plain", 500, 100, "mtt a normal one cannot show")[1]
        HideAndStash(free), HideAndStash(shut)
        T_ShutProcess(WinGetPID(shut))
        new := T_Copy(pair.normal, pair.normal)
        T_Asks(new)
        Eq(T_Prop(free, "Kept") " " T_Prop(shut, "Kept"), "0 " A_ScriptHwnd, "Kept on the two windows after the answer")
        Eq(Tracked() " " T_Icons() " " HwndToGroup(free), "1 1 ", "windows in the tray and icons after the answer")
        T_Takes(new, free)
        global T_Exits := 0
        own := OwnNumber()
        T_Post("Done.v1", new)
        T_Wait(() => IsObject(restCopy), "it does not stay for its window")
        Eq(T_Exits, 0, "ends")
        Eq(T_Prop(scriptGuiHwnd, "Rest.v1") " " T_Prop(scriptGuiHwnd, "HandOver.v1") " " T_Prop(scriptGuiHwnd, "GivenTo"), own " 0 0", "Rest.v1, HandOver.v1 and GivenTo")
        Eq(Visible(free) " " T_Prop(free, "Holder"), "0 4711", "the other window")
        ClickTray(WM_LBUTTONUP)
        Eq(Visible(shut) " " T_Marks(shut) " " T_Prop(shut, "Kept"), "1 none 0", "its window after a click")
        T_Ending(1, "it does not end with its last window")
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
}
Test_NormalCopyLeavesWhatTheProtectedOneKeeps() {
    ; After the setting was turned off: the windows go back to the list, as version 1.0.38 writes it.
    pair := T_Pair("hand over 4"), T_Play(pair, "normal")
    w := Victim("plain", 100, 100, "mtt back 1", "mtt back 2", "mtt kept")
    old := T_Copy(pair.protected, pair.protected)
    T_HasHidden(old, w*)
    T_SetProp(w[3], "Kept", old.window)
    T_StartBeside(old)
    T_Wait(() => T_Sent(old, "Done.v1") == A_ScriptHwnd, "the old copy did not get DONE")
    Eq(T_Offered(w) "|" Tracked() " " T_Icons(), "|2 1", "dialog, windows in the tray, icons")
    Eq(T_Marks(w[1]) ", " T_Marks(w[2]) ", " T_Prop(w[3], "Holder"), "none, none, 4711", "marks on the windows it took, and the holder of the third")
    Check(SavedHwnds().Has(w[1]) && SavedHwnds().Has(w[2]) && SavedHwnds().Count == 2, "the list: " T_SavedList())
    Eq(T_Words() " " T_Prop(scriptGuiHwnd, "HandOver.v1"), "0 0", "records with the word, and number of this copy")
    DllCall("RemovePropW", "Ptr", old.stub, "Str", "minimize-to-tray.HandOver.v1", "Ptr")
    T_NewStart()
    Eq(T_Offered(w), "1 2", "offered while the protected copy lives")
    T_EndCopy(old)
    T_NewStart()
    Eq(T_Offered(w), "1 2 3", "offered once the protected copy is gone")
}
Test_MarksStayUntilTheListIsWritten() {
    global HIDDEN_STATE_FILE
    pair := T_Pair("hand over 5"), T_Play(pair, "normal")
    w := Victim("plain", 100, 100, "mtt not written")[1]
    old := T_Copy(pair.protected, pair.protected), stateFile := HIDDEN_STATE_FILE
    T_HasHidden(old, w)
    T_Replaces(old)
    HIDDEN_STATE_FILE := T_SANDBOX "\no such folder\hidden.json"
    try {
        T_NewStart()
        Eq(Tracked() " " T_Marks(w), "1 mark and holder", "the tray, and the marks while the list cannot be written")
        own := T_Prop(scriptGuiHwnd, "HandOver.v1")
        Check(own && T_Prop(w, "Holder") == own, "number on the window " T_Prop(w, "Holder") ", of this copy " own)
    } finally {
        HIDDEN_STATE_FILE := stateFile
    }
    for entry in HiddenState_Records()
        KeepRecord(entry)
    Eq(T_Marks(w) " " T_Prop(scriptGuiHwnd, "HandOver.v1") " " T_SavedList(), "none 0 " w, "marks, number and list once it can be written")
}
Test_OldCopyIsWholeAgainWhenTheNewOneEnds() {
    pair := T_Pair("hand over 6"), T_Play(pair, "protected")
    w := Victim("plain", 100, 100, "mtt whole 1", "mtt whole 2", "mtt whole 3", "mtt in the dialog"), shut := Victim("plain", 500, 100, "mtt kept for a while")[1]
    HideAndStash(w[4]), T_NewStart()
    for hwnd in [w[1], w[2], w[3], shut]
        HideAndStash(hwnd)
    T_ShutProcess(WinGetPID(shut))
    own := OwnNumber()
    gone := T_Copy(pair.normal, pair.normal)
    T_EndCopy(gone)
    T_Post("HandOver.v1", gone)
    for taken in [0, 1] {
        new := T_Copy(pair.normal, pair.normal)
        T_Asks(new)         ; the one before it has ended already and got no answer
        Eq(Tracked() " " (IsObject(rescueGui) ? "dialog" : "no dialog"), "1 no dialog", "test setup: after the answer")
        if (taken)
            T_Takes(new, w[1])
        T_EndCopy(new)
        T_Wait(() => !IsObject(handOver), "this copy does not notice that the new one is gone")
        Eq(Tracked() " " T_Icons() " " A_IconHidden " " A_IsSuspended, "4 1 0 0", "tray, icons, own icon hidden, hotkeys off; taken " taken)
        for i, hwnd in [w[1], w[2], w[3], shut]
            Eq(Visible(hwnd) " " T_Prop(hwnd, "Holder") " " T_Prop(hwnd, "Kept"), "0 " own " 0", "window " i ": visible, number, Kept; taken " taken)
        Eq(T_Offered(w) " " T_Prop(scriptGuiHwnd, "GivenTo"), "4 0", "dialog, and GivenTo; taken " taken)
        ShellNotifyDelete(Only().trayUid)
        DiagHeartbeat(), Critical(false)
        Eq(T_Icons(), 1, "icons after a heartbeat; taken " taken)
    }
}
Test_OldCopyThatIsClosedMeanwhile() {
    ; Between its answer and DONE: with the new copy there the windows are that one's, else this copy shows them.
    pair := T_Pair("hand over 7"), T_Play(pair, "normal")
    w := Victim("plain", 100, 100, "mtt closed meanwhile 1", "mtt closed meanwhile 2")
    SetRunAsAdmin(1)
    for i, there in [true, false] {
        HideAndStash(w[i])
        new := T_Copy(pair.protected, pair.protected)
        T_Asks(new)
        wasCritical := Critical("On")       ; this copy does not look for the new one before its exit
        if (!there)
            T_EndCopy(new)
        T_Exit()
        Critical(wasCritical)
        Eq(Visible(w[i]) " " T_Marks(w[i]) " " SavedHwnds().Has(w[i]), there ? "0 mark and holder 0" : "1 none 0", "visible, marks, record; new copy there: " there)
        T_EndCopy(new)
        Suspend(false)
    }
}
Test_WindowOnItsWayToTheTrayIsShownAgain() {
    ; Another copy asks while a window has its icon and its record, but is not hidden yet. Writing the record
    ; walks the list of records, so that is where the question comes.
    global hiddenRecords
    pair := T_Pair("hand over 8"), T_Play(pair, "normal")
    w := Victim("plain", 100, 100, "mtt on its way")[1]
    SetRunAsAdmin(1)
    new := T_Copy(pair.protected, pair.protected)
    hiddenRecords := T_WatchedRecords()
    hiddenRecords.onWalk := () => OnHandOver(new.window, 0, 0, 0)
    HideAndStash(w)
    Critical(false)
    Check(T_Prop(scriptGuiHwnd, "GivenTo") == new.window, "test setup: no answer")
    Eq(Visible(w) " " T_Marks(w) " " Tracked() " " SavedHwnds().Count, "1 none 0 0", "visible, marks, windows in the tray, records")
    HideAndStash(w)
    Eq(Visible(w), 1, "visible after another try while the tray is with the other copy")
}
Test_NewCopyAsksOnlyTheRightOnes() {
    ; Beside a normal copy that starts: its own kind closes, so does a protected copy without a number;
    ; that one's rest and copies with another source are left alone.
    pair := T_Pair("hand over 9"), other := T_Pair("hand over 10"), T_Play(pair, "normal")
    same := T_Copy(pair.normal, A_AhkPath), silent := T_Copy(pair.protected, A_AhkPath), rests := T_Copy(pair.protected, A_AhkPath), portable := T_Copy(other.normal, A_AhkPath)
    T_SetProp(rests.stub, "Rest.v1", 4711), T_SetProp(portable.stub, "HandOver.v1", 4712)
    T_Replaces(rests, portable)
    T_Wait(() => !ProcessExist(same.pid) && !ProcessExist(silent.pid), "its own kind, or a protected copy without a number, still runs")
    Eq(DllCall("IsWindow", "Ptr", rests.window) " " T_Sent(rests, "messages") " " DllCall("IsWindow", "Ptr", portable.window) " " T_Sent(portable, "messages"), "1 0 1 0"
        , "the rest copy and a portable one: there, messages")
    T_File(pair.place "\source.txt", other.normal)
    foreign := T_Copy(pair.protected, A_AhkPath)
    T_SetProp(foreign.stub, "HandOver.v1", 4713)
    T_Replaces(rests, foreign)
    Eq(DllCall("IsWindow", "Ptr", foreign.window) " " T_Sent(foreign, "messages"), "1 0", "a protected copy of another source: there, messages")
}
Test_OnlyTheRightCopyGetsAnAnswer() {
    ; Messages come in the order they were sent, so once the last one has its answer the others have none.
    pair := T_Pair("hand over 11"), T_Play(pair, "protected")
    OwnNumber()
    liar := T_Copy(pair.normal, A_AhkPath), right := T_Copy(pair.normal, pair.normal), late := T_Copy(pair.normal, pair.normal)
    T_Post("HandOver.v1", liar), T_Post("HandOver.v1", { window: 0x7FFFFFF0 })
    if (!T_Asks(right))
        return
    Eq(handOver.pid, right.pid, "process that got the answer")
    T_Post("HandOver.v1", late), T_Post("Done.v1", late)
    Sleep(200)      ; both are in the queue already
    Eq(T_Prop(scriptGuiHwnd, "GivenTo") " " IsObject(handOver), right.window " 1", "the answer after another copy asked and said DONE")
    T_EndCopy(right)
    T_Wait(() => !IsObject(handOver), "this copy does not notice that the new one is gone")
    T_Asks(late)
}
Test_StartsWaitForEachOther() {
    pair := T_Pair("hand over 12")
    for side, files in Map("normal", [APP_DATA_DIR], "protected", [pair.place "\data", APP_DATA_DIR]) {
        T_Play(pair, side)
        for folder in files {
            path := folder "\start.lock", held := FileOpen(path, "w -rwd"), waited := false
            SetTimer(LetGoOfIt, -400)
            ReplaceRunningCopy()
            Check(waited, side " copy did not wait for " path)
        }
    }
    whose.lock := 0         ; as its stub window does
    try FileDelete(APP_DATA_DIR "\start.lock")
    FileDelete(pair.place "\data\start.lock")
    ReplaceRunningCopy()
    Eq((FileExist(APP_DATA_DIR "\start.lock") ? 1 : 0) " " (FileExist(pair.place "\data\start.lock") ? 1 : 0), "0 1", "files made by a protected copy: the person's, its own")
    T_Play(pair, "normal")
    ReplaceRunningCopy()
    Check(FileExist(APP_DATA_DIR "\start.lock"), "a normal copy did not make the file")

    LetGoOfIt() {
        waited := true
        held.Close()
    }
}
T_BecomeRest(pair, titles*) {
    ; This copy as the rest of a protected one, with these windows.
    global T_Exits := 0
    T_Play(pair, "protected")
    w := Victim("plain", 100, 100, titles*)
    for hwnd in w
        HideAndStash(hwnd)
    whose.adminRoot := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
    T_Setting(1)
    Suspend(true)
    A_IconHidden := true
    BecomeRestCopy()
    SetTimer(LookAtSetting, 0)      ; the rows look themselves
    return w
}
T_Setting(value) => RegWrite(value, "REG_DWORD", SettingsKey("app", whose.adminRoot), "RunAsAdmin")
Test_RestCopyDoesNothingElse() {
    pair := T_Pair("rest 1")
    try {
        w := T_BecomeRest(pair, "mtt of the rest 1", "mtt of the rest 2"), later := Victim("plain", 500, 100, "mtt after that")[1]
        HideAndStash(later)
        Eq(Visible(later) " " OnHideHwndRequest(later, 0, 0, 0), "1 0", "a window that is to be hidden, and the answer to a request")
        Eq(DllCall("GetPropW", "Ptr", scriptGuiHwnd, "Str", MTT_HIDE_HWND_NAME, "Ptr"), 0, "the sign that it takes requests")
        ShellNotifyDelete(Only().trayUid)
        DiagHeartbeat(), Critical(false), ReassertTrayIcons("test")
        Eq(T_Icons() " " A_IconHidden " " A_IsSuspended, "1 1 1", "icons, own icon hidden and hotkeys off after a repair")
        LookAtSetting()
        Eq(T_Exits, 0, "ends with two windows")
        RestoreAll(OnlyName())
        Eq(Visible(w[1]) " " Visible(w[2]), "1 1", "windows after Restore All")
        SetTimer(LookAtSetting, -1)
        T_Ending(1, "does not end with its last window")
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
}
Test_RestCopySeesTheSettingGoOff() {
    ; With normal rights Windows refuses the task, and the log says so: that is how this row sees the try. The file for it is there by then.
    if (!T_NormalRights())
        return
    pair := T_Pair("rest 2")
    try {
        T_BecomeRest(pair, "mtt of the rest")
        Eq(T_DiagLog(LookAtSetting), "", "log with the setting on")
        Eq(FileExist(pair.place ".logon"), "", "the file of the next logon with the setting on")
        T_Setting(0)
        Check(InStr(T_DiagLog(LookAtSetting), "REST the task"), "no try to make the task with the setting off")
        Check(FileExist(pair.place ".logon"), "the file of the next logon is not there after the try")
        Eq(T_DiagLog(LookAtSetting), "", "log of the look after that")
        restCopy.notBefore := 0
        Check(InStr(T_DiagLog(LookAtSetting), "REST the task"), "no second try after a while")
        restCopy.notBefore := 0, T_Setting(1)
        Eq(T_DiagLog(LookAtSetting), "", "log with the setting on again")
    } finally {
        try FileDelete(pair.place ".logon")
        Check(!FileExist(pair.place ".logon"), "test setup: the file of the next logon could not be deleted")
        try RegDeleteKey(whose.adminRoot)
    }
}
Test_RestCopyGoesToTheNextProtectedCopy() {
    ; First from the side of the rest, then from the side of the new one.
    pair := T_Pair("rest 3")
    try {
        w := T_BecomeRest(pair, "mtt of the rest")
        source := T_Copy(pair.normal, pair.normal), next := T_Copy(pair.protected, pair.protected)
        T_Post("HandOver.v1", source)       ; no answer for that one
        if (!T_Asks(next))
            return
        Eq(Tracked() " " T_Icons() " " T_Prop(w[1], "Kept"), "0 0 0", "windows in the tray, icons and Kept after the answer")
        T_Takes(next, w[1])
        T_Post("Done.v1", next)
        T_Ending(1, "the rest does not end after DONE")
        T_Exit()
        Eq(Visible(w[1]) " " T_Prop(w[1], "Holder") " " (DirExist(pair.place) ? "there" : "gone"), "0 4711 there", "the window, its number and the folder after the end")
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
    T_EndCopy(source), T_EndCopy(next)
    T_SettingIsOff(), T_PlayNobody()
    T_Play(pair, "protected")
    rest := T_Copy(pair.protected, pair.protected)
    T_SetProp(rest.stub, "Rest.v1", 4711), T_SetProp(w[1], "Kept", rest.window)
    T_StartBeside(rest)
    Eq(T_Offered(w) "|" Tracked() " " T_Prop(w[1], "Holder") " " T_Prop(w[1], "Kept"), "|1 " OwnNumber() " 0", "dialog, tray, number and Kept of the window")
    T_Wait(() => T_Sent(rest, "Done.v1") == A_ScriptHwnd, "the rest did not get DONE")
}
Test_ExitTellsTheRestCopyWhatToDo() {
    global T_Exits, cleanupRestoreOnExit
    pair := T_Pair("rest 4"), T_Play(pair, "normal")
    rest := T_Copy(pair.protected, pair.protected)
    T_SetProp(rest.stub, "Rest.v1", 4711)
    try {
        for show in [false, true] {
            T_Exits := 0
            SetTimer(DoExitWithChoice.Bind(show), -1)
            T_Ending(1, "the app does not end")
            if (show)
                T_Wait(() => !ProcessExist(rest.pid), "the rest copy did not close with 'show the windows'")
            else
                Sleep(300), Eq(DllCall("IsWindow", "Ptr", rest.window), 1, "the rest copy after 'leave hidden'")
        }
    } finally {
        cleanupRestoreOnExit := true
    }
}
Test_FolderGoesWithTheProtectedCopy() {
    ; Only at an end with the setting off, and not when the session ends.
    pair := T_Pair("leaving")
    T_Play(pair, "protected")
    whose.adminRoot := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
    try {
        for way in [[1, "Menu"], [0, "Logoff"], [0, "Shutdown"]] {
            T_Setting(way[1])
            T_Exit(way[2])
            Check(T_RemovalHasEnded(), "a removal runs: setting " way[1] ", end by " way[2])
        }
        Check(DirExist(pair.place), "the folder is gone too early")
        T_Exit("Close")
        T_Wait(() => !DirExist(pair.place), "the folder stays when the setting is off")
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
}
T_AccountSid(account) {
    ; The SID of any account. LookupSid() takes only a person's, and Windows counts the system among the groups.
    if (RegExMatch(account, "^S-1-"))
        return account
    sid := Buffer(68), place := Buffer(512)
    if (!DllCall("advapi32\LookupAccountNameW", "Ptr", 0, "Str", account, "Ptr", sid, "UInt*", 68, "Ptr", place, "UInt*", 256, "Int*", &kind := 0))
        throw OSError()
    return SidText(sid.Ptr)
}
Test_RemovalTaskSaysExactlyThis() {
    ; It is not registered here: that needs the rights of an administrator (a probe of its own).
    task := RemovalTask(T_Sid(), (*) => "C:\Program Files"), system := SystemFolder(), place := "C:\Program Files\minimize-to-tray-protected\" T_Sid()
    account := task.Principal.UserId        ; Windows can give it back by its name, in its own language
    Eq(T_AccountSid(account) " " task.Principal.LogonType " " task.Principal.RunLevel, "S-1-5-18 5 1", "account, kind of logon, highest rights, for the account " account)
    Eq(task.Triggers.Count " " task.Triggers.Item[1].Type " " task.Triggers.Item[1].UserId, "1 9 " T_Sid(), "triggers: how many, a logon, whose")
    Eq(task.Actions.Count, 1, "actions")
    action := task.Actions.Item[1]
    Eq(action.Path, system "\cmd.exe", "program")
    Eq(action.Arguments, '/d /c rd /s /q "' place '" <"' place '.logon" & if not exist "' place '" (del /q "' place '.logon" & rd "C:\Program Files\minimize-to-tray-protected" & "' system
        . '\schtasks.exe" /delete /tn minimize-to-tray-remove-' T_Sid() ' /f)', "arguments")
    Eq((task.Settings.DisallowStartIfOnBatteries ? 1 : 0) " " (task.Settings.StopIfGoingOnBatteries ? 1 : 0), "0 0", "kept from running on battery")
    Eq(T_AsWindowsSays(RemovalTaskRights(T_Sid())), T_AsWindowsSays("O:BAD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;" T_Sid() ")"), "owner and list")
    said := 0
    try RemovalTask(T_Sid(), (*) => "C:\%TEMP%")
    catch OSError as e
        said := e.Number
    Eq(said, 123, "error for a path that cmd would change")
}
Test_TaskThatIsNotThereIsNoError() {
    Eq(TaskIsThere("minimize-to-tray-test-none") " " DeleteTask("minimize-to-tray-test-none"), "0 0", "there, and the answer of the deletion")
    global SCHED_TASK_NAME
    appTask := SCHED_TASK_NAME, SCHED_TASK_NAME := "minimize-to-tray-test"
    try {
        T_LoginTask(A_AhkPath)
        Eq(TaskIsThere(SCHED_TASK_NAME) " " DeleteTask(SCHED_TASK_NAME) " " TaskIsThere(SCHED_TASK_NAME), "1 0 0", "there, the answer of the deletion, there after it")
    } finally {
        try DeleteTask(SCHED_TASK_NAME)
        SCHED_TASK_NAME := appTask
    }
}
Test_SettingOffAsksNobody() {
    ; No protected copy there, the setting off: no message, no property, and nobody gets an answer.
    pair := T_Pair("setting off"), T_Play(pair, "normal")
    FileDelete(pair.place "\source.txt")
    w := Victim("plain", 100, 100, "mtt with the setting off")[1]
    beside := T_Copy(pair.programs "\portable\minimize-to-tray.exe", A_AhkPath), protected := T_Copy(pair.protected, pair.protected)
    HideAndStash(w)
    T_StartBeside(beside, protected)
    OnRescueCancel()
    Eq(T_Sent(beside, "messages") " " T_Sent(protected, "messages"), "0 0", "messages to the copies beside this one")
    T_File(pair.place "\source.txt", pair.normal)
    T_Post("HandOver.v1", protected)
    Sleep(200)
    Eq(Tracked() " " T_Marks(w) " " T_Words() " " IsObject(handOver), "1 none 0 0", "windows in the tray, marks, records with the word, a hand-over")
    for name in ["HandOver.v1", "Rest.v1", "GivenTo"]
        Eq(T_Prop(scriptGuiHwnd, name), 0, name " on this copy")
}
; Rows for every start. T_Said() answers the app's message boxes; an end of the app is caught by T_CatchExit().
T_Said(action, button := 0) {
    ; What the app's message boxes say while action runs. button: 6 = Yes, 7 = No, 0 = close.
    said := ""
    SetTimer(Answer, 50)
    try action()
    finally
        SetTimer(Answer, 0)
    return said

    Answer() {
        if (box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())) {
            said .= WinGetText(box)
            asks := DllCall("GetDlgItem", "Ptr", box, "Int", button, "Ptr")         ; a message with OK alone has no such button
            PostMessage(asks ? 0x0111 : 0x0010, asks ? button : 0, 0, , box)        ; WM_COMMAND, WM_CLOSE
        }
    }
}
T_Ends(action, what) {
    ; Runs it in a thread of its own, which the end of the app ends. Returns the exit code, or "goes on".
    global T_Exits := 0, T_ExitCode := 0
    over := false
    SetTimer(Act, -1)
    T_Wait(() => over || T_Exits, what)
    return T_Exits ? Format("0x{:X}", T_ExitCode) : "goes on"

    Act() {
        action()
        over := true
    }
}
T_HasWord(words, word) => InStr(" " words " ", " " word " ") ? true : false
T_Start(words, &asked := "") {
    ; DecideStart() for a process as the words say: elevated, elevating, updatefailed, starter (it waits), on, guarded, mine; copy (a
    ; protected one), and for that one off, gone (the settings key), another, and the source: other, away, shut.
    list := "", has := T_HasWord.Bind(words)
    note(what, answer) {
        list .= (list == "" ? "" : " ") what
        return answer
    }
    answer := DecideStart({ elevated: has("elevated"), elevating: has("elevating"), failed: has("updatefailed"), copyOf: has("copy") ? "S-1" : ""
        , on: has("on"), guarded: has("guarded"), waits: (*) => note("starter", has("starter")), mine: (*) => note("mine", has("mine"))
        , setting: (*) => note("setting", has("off") ? "off" : has("gone") ? "gone" : "on"), another: (*) => note("another", has("another"))
        , source: (*) => note("source", has("other") ? "other" : has("away") ? "gone" : has("shut") ? "unknown" : "same") })
    asked := list
    return answer
}
Test_StartTable() {
    ; The table of section "Every start", every line with every answer, and what is asked for it.
    for row in [
        ["",                                "run",                  ""],                ; 1
        ["elevating starter",               "run",                  ""],
        ["updatefailed",                    "run",                  ""],
        ["on elevating",                    "run",                  "starter"],         ; 2
        ["on elevating starter",            "no rights",            "starter"],
        ["on updatefailed",                 "run",                  "starter"],
        ["on mine",                         "ask for protected",    "mine"],            ; 3
        ["on",                              "ask for own",          "mine"],            ; 4
        ["elevated on",                     "run",                  ""],                ; 5, all elevated
        ["elevated on elevating",           "run",                  ""],
        ["elevated",                        "run",                  ""],                ; 6
        ["elevated elevating",              "run",                  ""],
        ["elevated on guarded",             "make",                 ""],                ; 7
        ["elevated on guarded elevating starter", "make",           ""],
        ["elevated on guarded updatefailed", "make",                ""],
        ["copy elevated guarded",           "run",                  "setting source"],  ; 8
        ["copy elevated guarded elevating", "run",                  "setting source"],
        ["copy elevated guarded other",     "start source",         "setting source"],
        ["copy elevated guarded away",      "run and ask",          "setting source"],
        ["copy elevated guarded shut",      "run",                  "setting source"],
        ["copy elevated guarded another",   "run",                  "setting source"],
        ["copy elevated guarded off",       "leave",                "setting another"], ; 9
        ["copy elevated guarded off other", "leave",                "setting another"],
        ["copy elevated guarded off another", "end",                "setting another"],
        ["copy elevated guarded gone",      "remove",               "setting another"], ; 10
        ["copy elevated guarded gone another", "end",               "setting another"],
        ["copy",                            "pass on",              ""],                ; 11
        ["copy elevating",                  "pass on",              ""],
    ] {
        Eq(T_Start(row[1], &asked), row[2], "answer for '" row[1] "'")
        Eq(asked, row[3], "asked for '" row[1] "'")
    }
}
T_Chain(first, world) {
    ; Plays one start to its end: who starts whom, as GoOnHere() does it, until one copy runs or none is left.
    ; first: the words of T_Start() for the first copy. world: rights (Windows gives them after a Yes), yes, mine (the
    ; protected copy is this version), off, breaks (it cannot be made).
    has := T_HasWord.Bind(world), setting := has("off") ? "" : "on ", mine := has("mine") ? "mine " : "", prompts := 0, path := "", now := first
    Loop 12 {
        answer := T_Start(now " " (InStr(now, "copy") ? (has("off") ? "off" : "") : setting mine))
        path .= (path == "" ? "" : ", ") answer
        next := ""
        switch answer {
            case "ask for protected", "ask for own":
                prompts++
                if (has("yes")) {
                    rights := has("rights") ? "elevated guarded " : ""
                    next := (answer == "ask for own") ? rights "elevating starter" : "copy " rights "elevating"
                }
            case "make":
                if (!has("breaks"))         ; else the copy that waits runs, as after "no rights"
                    mine := "mine ", next := "copy elevated guarded elevating"
            case "start source": next := " "
            case "leave": next := " "
            case "pass on": next := InStr(now, "elevating") ? "elevating" : " "
        }
        if (next == "")
            return prompts " prompts: " path
        now := next
    }
    return "endless: " path
}
Test_NoStartIsEndless() {
    protected := "copy elevated guarded"
    for row in [
        ["", "yes rights",              "1 prompts: ask for own, make, run"],
        ["", "yes rights mine",         "1 prompts: ask for protected, run"],
        ["", "yes rights breaks",       "1 prompts: ask for own, make"],
        ["", "",                        "1 prompts: ask for own"],
        ["", "mine",                    "1 prompts: ask for protected"],
        ["", "yes",                     "1 prompts: ask for own, no rights"],
        ["", "yes mine",                "1 prompts: ask for protected, pass on, run"],
        ["", "off yes rights mine",     "0 prompts: run"],
        [protected " other", "yes rights", "1 prompts: start source, ask for own, make, run"],
        [protected " other", "",        "1 prompts: start source, ask for own"],
        [protected " other", "yes",     "1 prompts: start source, ask for own, no rights"],
        [protected, "off yes rights",   "0 prompts: leave, run"],
        ["copy", "yes rights mine",     "1 prompts: pass on, ask for protected, run"],
        ["copy", "yes mine",            "1 prompts: pass on, ask for protected, pass on, run"],
        ["copy elevating", "yes mine",  "0 prompts: pass on, run"],
    ]
        Eq(T_Chain(row[1], row[2]), row[3], "a start of '" row[1] "' where '" row[2] "'")
}
Test_ProtectedCopyLooksAtTheTableTwice() {
    ; The suite cannot start the compiled app, so look in the source: before the other copies close and after it.
    code := ""
    Loop Parse FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`n", "`r"
        code .= RegExMatch(A_LoopField, "^\s*(;|$)") ? "" : A_LoopField "`n"
    Check(InStr(code, "`nSetWhose()`nif (HasArg(" '"--veloapp-uninstall"' "))`n    Uninstall(), ExitApp(0)`nif (!StartedByVelopack())`n    GoOnHere(StartAnswer())`nReplaceRunningCopy()`nif (whose.copyOf != " '"")' "`n    GoOnHere(StartAnswer())`n")
        , "the order of the first steps of a start")
}
T_WhoHasWhat(words) {
    answer := T_Decide(words)
    return (answer.sid == "" ? "nobody" : answer.sid) (answer.on ? ", on" : "") (answer.guarded ? ", guarded" : "") (answer.say ? ", message " answer.say : "")
}
Test_WhoIsGuarded() {
    for words, wanted in Map("", "nobody", "own-on", "S-person, on", "own-on all", "S-person, on", "own-on unknown", "nobody, message 1"
        , "elevated", "nobody", "elevated own-on", "nobody", "elevated on", "S-person, on, guarded", "elevated on all", "S-person, on", "elevated on hook", "S-person, on, guarded"
        , "elevated on no-folder", "nobody", "copy-S-person", "S-person", "elevated copy-S-person", "S-person, guarded", "elevated copy-S-person all", "S-person, guarded"
        , "elevated copy-S-mine unknown", "S-mine, guarded"
        , "elevated unknown elevating", "nobody", "elevated unknown elevating alone", "nobody, message 2", "elevated closed elevating alone", "nobody, message 2"
        , "elevated unknown elevating alone hook", "nobody")
        Eq(T_WhoHasWhat(words), wanted, "for '" words "'")
    Eq(AllElevated(UserSid()), false, "all elevated, for this normal program")
}
Test_WaitingCopyIsKnownByItsProgram() {
    other := T_Programs("waiting") "\other.exe"
    FileCopy(A_AhkPath, other)
    same := WinGetPID(Victim("plain", 100, 100, "mtt the same program")[1]), stranger := WinGetPID(VictimOf(other, "plain", 500, 100, ["mtt another program"])[1])
    gone := WinGetPID(Victim("plain", 100, 400, "mtt a program that ends")[1])
    T_EndCopy({ pid: gone })        ; and the end of the row does not close that number once more
    Eq(WaitingStarter(["/elevating", String(same)]), same, "a process of the same program")
    Eq(WaitingStarter(["/updatefailed", "/ELEVATING", String(same)]), same, "the same, with another word before it")
    for given in [["/elevating", String(stranger)], ["/elevating", String(gone)], ["/elevating", String(ProcessExist())], ["/elevating"], [], [String(same)]
        , ["/elevating", "x" same], ["/elevating", same ".5"], ["/elevating", "-1"], ["/elevating", "99999999999999999999"], ["/elevating", "/updatefailed", String(same)]]
        Eq(WaitingStarter(given), 0, "nobody waits: " (given.Length ? given[1] : "nothing") " " (given.Length > 1 ? given[2] : ""))
}
T_Asked(answer) => (answer.done ? "done" : "not done") ", " answer.error
Test_AnswerToTheQuestionForRights() {
    line := "", folder := ""
    ends(code) => ((what, where) => (line := what, folder := where, code))
    for code, wanted in Map(0, "done, 0", 0x21000000, "not done, 0", 0x20000005, "not done, 5", 0x2000054B, "not done, 1355")
        Eq(T_Asked(AskForRights('"C:\a.exe" /elevating 7', ends(code))), wanted, "the step ends with " Format("0x{:X}", code))
    Eq(line " in " folder, '*RunAs "C:\a.exe" /elevating 7 in ' A_WinDir, "what is started, and where")
    for code, name in Map(1, "0x1", 0x20000000, "0x20000000", -1073741819, "0xC0000005", 0x20010005, "0x20010005", 259, "0x103")
        Eq(T_Asked(AskForRights("x", ends(code))), "not done, the step with administrator rights ended unexpectedly, with the number " name ".", "the step ends with " code)
    Eq(T_Asked(AskForRights("x", (*) => "")), "done, 0", "a start without waiting")
    no(*) {
        DllCall("SetLastError", "UInt", 1223)       ; ERROR_CANCELLED: what a No is (spelling: allow)
        throw Error("a No")
    }
    Eq(T_Asked(AskForRights("x", no)), "not done, 0", "a No")
    missing := T_SANDBOX "\no such program.exe"
    Eq(T_Asked(AskForRights("x", (*) => Run('"' missing '"'))), "not done, 2", "a program that is not there")
    Eq(T_Asked(AskForRights("x", (*) => RunWait('"' A_ComSpec '" /c exit 5', , "Hide"))), "not done, the step with administrator rights ended unexpectedly, with the number 0x5."
        , "a real program's exit code")
}
Test_StartEndsOrGoesOnByTheAnswer() {
    ; What a normal copy does with it: the prompt itself is never opened here.
    pair := T_Pair("goes on"), T_Play(pair, "normal")
    line := "", way := "", told := 0
    ask(what, how := "") {
        line := what, way := (how == "") ? "does not wait" : (how == RunWaitWithBoxes) ? "waits" : "another way"
        return told
    }
    own := '"' A_ScriptFullPath '" /elevating ' ProcessExist(), protected := '"' pair.protected '" /elevating'
    for row in [["ask for own", own, "waits"], ["ask for protected", protected, "does not wait"]] {
        for answer in [[true, 0, "0x0", 0], [false, 0, "goes on", 0], [false, 5, "goes on", 1], [false, "words", "goes on", 1]] {
            told := { done: answer[1], error: answer[2] }, whose.say := 0, whose.error := 0, which := row[1]     ; a closure does not see a loop's variable
            Eq(T_Ends(() => GoOnHere(which, ask), "no end and no going on"), answer[3], row[1] ", " T_Asked(told))
            Eq(line ", " way, row[2] ", " row[3], "what is asked for by '" row[1] "'")
            Eq(whose.say " " whose.error, answer[4] " " answer[2], "message after the start, " row[1] ", " T_Asked(told))
        }
    }
    Eq(T_Ends(() => GoOnHere("no rights", ask), "no end and no going on"), "0x21000000", "a copy without rights that somebody waits for")
    Eq(T_Ends(() => GoOnHere("end", ask), "no end and no going on"), "0x0", "beside another protected copy")
    Eq(T_Ends(() => GoOnHere("run", ask), "no end and no going on"), "goes on", "a copy that runs")
}
; Rows for the start of the program's own file, RunWaitWithBoxes(). None of them asks Windows for rights: that call is played, or starts cmd without the verb.
T_WindowsText(code) => RegExReplace(OSError(code).Message, "^\(\S+\)\s*|\s+$")
T_TextAt(info, at) => (place := NumGet(info, at, "Ptr")) ? StrGet(place, "UTF-16") : "none"
T_Hidden(info) => (NumPut("Int", 0, info, 48), ShellStart(info))        ; the real call, without a window: SW_HIDE
T_Handle(handle) => ((info) => (NumPut("Ptr", handle, info, 104), A_LastError := 1223, 1))      ; Windows says that it has started a program, gives this handle, and leaves the number of a No behind
T_ThisProcess(rights) => DllCall("OpenProcess", "UInt", rights, "Int", 0, "UInt", ProcessExist(), "Ptr")
T_EndedWithoutItsCode() {
    ; A real program that has ended with 7, by a handle that allows a wait and nothing else: Windows does not give its exit code, and says error 5.
    ; The first handle has every right and is held from the start until the second one is there. The wait for the end has no limit of time: Windows' signal ends it.
    program := A_ComSpec, arguments := "/c exit 7", folder := A_WinDir, info := Buffer(112, 0), code := 4711
    NumPut("UInt", info.Size, "UInt", 0x40, info)       ; SEE_MASK_NOCLOSEPROCESS
    NumPut("Ptr", 0, "Ptr", StrPtr(program), "Ptr", StrPtr(arguments), "Ptr", StrPtr(folder), "Int", 0, info, 16)       ; SW_HIDE
    started := DllCall("shell32\ShellExecuteExW", "Ptr", info), first := NumGet(info, 104, "Ptr")
    Check(started && first, "test setup: a program that ends does not start")
    Eq(DllCall("WaitForSingleObject", "Ptr", first, "UInt", 0xFFFFFFFF, "UInt"), 0, "test setup: the wait for the end of a program")
    Eq(DllCall("GetExitCodeProcess", "Ptr", first, "Int*", &code) " " code, "1 7", "test setup: the exit code of a program that has ended, by a handle with every right")
    second := DllCall("OpenProcess", "UInt", 0x100000, "Int", 0, "UInt", DllCall("GetProcessId", "Ptr", first, "UInt"), "Ptr")       ; SYNCHRONIZE
    DllCall("CloseHandle", "Ptr", first)
    Check(second, "test setup: a handle that allows a wait and nothing else")
    refused := DllCall("GetExitCodeProcess", "Ptr", second, "Int*", &code) ? "no error" : A_LastError
    Eq(refused, 5, "test setup: the exit code of a program that has ended, by that handle")        ; ERROR_ACCESS_DENIED
    return second
}
T_Waited(command, start, close := Release) {
    ; The exit code, or what AskForRights() reads after a failure: the number and Windows' text.
    try return "ended with " RunWaitWithBoxes(command, A_WinDir, start, close)
    catch as e {
        code := A_LastError
        return "failed with " code " " e.Extra
    }
}
Test_StartOfTheOwnFileLetsWindowsShowBoxes() {
    seen := "", size := 0, flags := 0, rest := 0
    look(info) {
        size := info.Size " " NumGet(info, 0, "UInt"), flags := Format("0x{:X}", NumGet(info, 4, "UInt")), rest := NumGet(info, 52, "UInt")
        for at in [8, 56, 64, 72, 80, 88, 96, 104]      ; hwnd, hInstApp, lpIDList, lpClass, hkeyClass, dwHotKey, hIcon, hProcess
            rest := rest || NumGet(info, at, "Ptr")
        seen := T_TextAt(info, 16) "|" T_TextAt(info, 24) "|" T_TextAt(info, 32) "|" T_TextAt(info, 40) "|" NumGet(info, 48, "Int")
        A_LastError := 1223
        return 0
    }
    for row in [['*RunAs "C:\a folder\a.exe" /elevating 7', "RunAs|C:\a folder\a.exe|/elevating 7|" A_WinDir "|1"]
        , ['*RunAs "C:\a.exe"', "RunAs|C:\a.exe|none|" A_WinDir "|1"], ['"C:\a.exe" "b c" d', 'none|C:\a.exe|"b c" d|' A_WinDir "|1"]] {
        seen := "", T_Waited(row[1], look)
        Eq(seen, row[2], "verb, program, arguments, folder and SW_SHOWNORMAL for " row[1])
        Eq(size, "112 112", "size of the structure, and what it says itself")
        Eq(flags, "0x40", "flags: 0x400 would forbid Windows' boxes, 0x800000 would go around its check of a downloaded file")
        Eq(rest, 0, "every other field")
    }
    seen := "", said := T_Waited("C:\a.exe", look)
    Eq(seen "|" said, "|failed with 87 " T_WindowsText(87), "a program without quotes starts nothing")
}
Test_ExitCodeOfTheOwnFileIsTheProgramsOwn() {
    ; A real program by Windows' real call. 259 is also the number for "still running", and 1223 that of a No.
    for code in [0, 5, 259, 1223, 0x20000005, 0x21000000, -1073741819]
        Eq(T_Waited('"' A_ComSpec '" /c exit ' code, T_Hidden), "ended with " code, "cmd that ends with " code)
}
Test_MessagesAreAnsweredWhileTheOwnFileRuns() {
    ; The other program ends only once a function of this script has run for one of its messages; without that it gives up and ends with 9.
    ; What comes in the first half second does not count: that can still be before the wait.
    answered := T_SANDBOX "\answered", child := T_SANDBOX "\asks.ahk", message := MessageNumber("Test.v1"), since := 0, pid := 0
    T_File(child, "#NoTrayIcon`nLoop 400 {`n    if FileExist(A_Args[1])`n        ExitApp(7)`n    DllCall('PostMessageW', 'Ptr', Integer(A_Args[2]), 'UInt', Integer(A_Args[3]), 'Ptr', 0, 'Ptr', 0)`n    Sleep(50)`n}`nExitApp(9)`n")
    starts(info) {
        Run(Format('"{1}" "{2}" "{3}" {4} {5}', A_AhkPath, child, answered, A_ScriptHwnd, message), , , &made)
        pid := made, T_Pids.Push(pid)
        NumPut("Ptr", DllCall("OpenProcess", "UInt", 0x101000, "Int", 0, "UInt", pid, "Ptr"), info, 104)      ; SYNCHRONIZE, PROCESS_QUERY_LIMITED_INFORMATION
        since := A_TickCount
        return 1
    }
    answer(*) {
        if (since && A_TickCount - since > 500 && !FileExist(answered))
            FileAppend("", answered)
        return 0
    }
    OnMessage(message, answer)
    try said := T_Waited('"C:\a.exe"', starts)
    finally
        OnMessage(message, answer, 0)
    Eq(said, "ended with 7", "the program that waits for an answer to its messages")
    T_EndCopy({ pid: pid })
}
Test_UnknownEndOfTheOwnFileIsAFailure() {
    ; Never an exit code, 0 least of all: that would read as done.
    Eq(T_Waited('"C:\a.exe"', T_Handle(0)), "failed with 1359 " T_WindowsText(1359), "Windows gives no handle")
    Eq(T_Waited('"C:\a.exe"', T_Handle(T_ThisProcess(0x1000))), "failed with 5 " T_WindowsText(5), "a handle that allows no wait")       ; PROCESS_QUERY_LIMITED_INFORMATION
    Eq(T_Waited('"C:\a.exe"', T_Handle(T_EndedWithoutItsCode())), "failed with 5 " T_WindowsText(5), "a handle that does not give the exit code")
}
Test_HandleOfTheOwnFileIsClosedOnce() {
    closed := ""
    close(held) {
        for one in held
            closed .= one " "
        Release(held)
    }
    handle := 0
    keeps(info) {
        done := T_Hidden(info), handle := NumGet(info, 104, "Ptr")
        return done
    }
    Eq(T_Waited('"' A_ComSpec '" /c exit 3', keeps, close), "ended with 3", "test setup: a program that ends")
    Eq(closed, handle " ", "closed after an exit code")
    for what, given in Map("a failed wait", T_ThisProcess(0x1000), "no exit code", T_EndedWithoutItsCode()) {
        Check(given, "test setup: a handle for " what)
        closed := "", said := T_Waited('"C:\a.exe"', T_Handle(given), close)
        Eq(said, "failed with 5 " T_WindowsText(5), "test setup: " what)
        Eq(closed, given " ", "closed after " what)
    }
    closed := "", T_Waited('"C:\a.exe"', T_Handle(0), close), T_Waited('"C:\a.exe"', (*) => 0, close)
    Eq(closed, "", "closed when there is no handle")
    ; Without a function of the row's, after a failure: an event with a name is gone once its last handle is closed. This handle allows no wait.
    name := "mtt-test-gone-" ProcessExist()
    given := DllCall("CreateEventExW", "Ptr", 0, "Str", name, "UInt", 0, "UInt", 2, "Ptr")       ; EVENT_MODIFY_STATE, without SYNCHRONIZE
    there := DllCall("OpenEventW", "UInt", 0x100000, "Int", 0, "Str", name, "Ptr")
    Check(given && there, "test setup: an event that is found by its name")
    DllCall("CloseHandle", "Ptr", there)
    Eq(T_Waited('"C:\a.exe"', T_Handle(given)), "failed with 5 " T_WindowsText(5), "test setup: an event that allows no wait")
    Eq(DllCall("OpenEventW", "UInt", 0x100000, "Int", 0, "Str", name, "Ptr"), 0, "the handle is still open")
}
Test_NumberOfTheFailureIsNotLost() {
    ; The clean-up leaves the number of a No behind, and a call of Windows before the start has left it, too.
    close(held) => (Release(held), A_LastError := 1223)
    Eq(T_Waited('"C:\a.exe"', T_Handle(T_ThisProcess(0x1000)), close), "failed with 5 " T_WindowsText(5), "a failed wait")
    Eq(T_Waited('"C:\a.exe"', T_Handle(T_EndedWithoutItsCode()), close), "failed with 5 " T_WindowsText(5), "no exit code")
    for code, wanted in Map(5, 5, 1223, 1223, 0, 1359) {
        given := code
        Eq(T_Waited('"C:\a.exe"', (*) => (A_LastError := given, 0)), "failed with " wanted " " T_WindowsText(wanted), "Windows starts nothing and says " code)
    }
    A_LastError := 1223
    Eq(T_Waited('"C:\a.exe"', (*) => 0), "failed with 1359 " T_WindowsText(1359), "Windows starts nothing and says no number")
}
T_AskedForOwnFile(code) {
    ; The ask of TurnOn() and GoOnHere() with a start that Windows refuses with this number. Another way to start is not taken: it could open Windows' question.
    refuses(*) => (A_LastError := code, 0)
    return (line, how := "") => (how == RunWaitWithBoxes) ? AskForRights(line, (command, folder) => RunWaitWithBoxes(command, folder, refuses)) : { done: false, error: "another way to start" }
}
T_OwnFileIsRefused(code) => T_AfterAsking(T_AskedForOwnFile(code))
T_AfterAsking(ask) {
    ; What the person gets in both places: the setting, the log, message boxes; what a start goes on with.
    global runAsAdminState
    said := "", was := whose.Clone(), whose.sid := UserSid()
    try {
        runAsAdminState := 1
        box := T_Said(() => said := T_DiagLog(() => TurnOn(was, ask)))
        setting := runAsAdminState
    } finally {
        runAsAdminState := 0
        UpdateRunAsAdminUI()
    }
    whose.say := 0, whose.error := 0
    end := T_Ends(() => GoOnHere("ask for own", ask), "no end and no going on")
    return { setting: setting, log: said, box: box, start: end ", " whose.say " " whose.error }
}
Test_NoAtABoxOfWindowsIsSilent() {
    ; "Don't run" at its warning about a downloaded file and a No to its question for rights have the same number.
    got := T_OwnFileIsRefused(1223)
    Eq(got.setting " '" got.log "' '" got.box "'", "0 '' ''", "setting, log and message box after the switch")
    Eq(got.start, "goes on, 0 0", "a start with the setting on, and its message")
}
Test_RefusedStartOfTheOwnFileIsTold() {
    ; Also when Windows has shown a box of its own first: it does not say whether it did.
    got := T_OwnFileIsRefused(5)
    Eq(got.setting " " T_Told(got.log), "0 Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again.", "setting and notification after the switch")
    Check(InStr(got.log, "ADMIN could not restart as administrator: error 5, " T_WindowsText(5) "`n"), "the log after the switch: <" got.log ">")
    Eq(got.box, "", "message box after the switch")
    Eq(got.start, "goes on, 1 5", "a start with the setting on, and its message")
}
; Rows for the look at the program's file, ShellStart(). Windows' own start is played in all of them: for a file that is not there it would show a box, and the suite would stand still.
T_LookAt(path) => (DllCall("GetFileAttributesW", "Str", path, "UInt") == 0xFFFFFFFF) ? A_LastError : 0        ; Windows' number, or 0 for a file that is there
T_PlayedCall(calls, code := "") {
    ; Stands for DllCall() in ShellStart(): notes what is called, for which program, and starts nothing. code: the number that Windows leaves behind, or "" for none.
    play(what, kind, info) {
        calls.Push(what " " T_TextAt(info, 24))
        if (code != "")
            A_LastError := code
        return 0
    }
    return play
}
T_PlayedStart(program, calls, code := "") => T_Waited('"' program '"', (info) => ShellStart(info, T_PlayedCall(calls, code)))
Test_OwnFileThatIsNotThereIsNotStarted() {
    calls := [], missing := T_Programs("no program") "\a.exe"
    Eq(T_LookAt(missing), 2, "test setup: Windows' number for a file that is not there")
    Eq(T_PlayedStart(missing, calls, 1223), "failed with 2 " T_WindowsText(2), "a file that is not there")
    Eq(calls.Length, 0, "how often Windows is asked to start it")
}
Test_OwnFileInAFolderThatIsNotThereIsNotStarted() {
    calls := [], missing := T_SANDBOX "\no folder for a program\a.exe"
    Eq(T_LookAt(missing), 3, "test setup: Windows' number for a folder that is not there")
    Eq(T_PlayedStart(missing, calls, 1223), "failed with 3 " T_WindowsText(3), "a file in a folder that is not there")
    Eq(calls.Length, 0, "how often Windows is asked to start it")
}
Test_AnyOtherLookLeavesTheOwnFileToWindows() {
    ; What is said then is what the start says. When that says no number, the look's own is not taken for it.
    there := T_File(T_Programs("a program") "\a.exe", "x"), noName := T_SANDBOX "\a|b.exe"
    Eq(T_LookAt(there), 0, "test setup: a file that is there")
    Eq(T_LookAt(noName), 123, "test setup: Windows' number for a name that no file can have")       ; ERROR_INVALID_NAME
    for path in [there, noName] {
        for code, wanted in Map(5, 5, "", 1359) {
            calls := []
            Eq(T_PlayedStart(path, calls, code), "failed with " wanted " " T_WindowsText(wanted), "the start of " path " says '" code "'")
            Eq(calls.Length, 1, "how often Windows is asked to start " path)
            Eq(calls.Length ? calls[1] : "", "shell32\ShellExecuteExW " path, "what is called, and for which program")
        }
    }
}
Test_OwnFileThatIsNotThereIsTold() {
    ; Its file was renamed or deleted while the app runs.
    calls := [], missing := T_Programs("no program to tell of") "\a.exe"
    starts(info) => ShellStart(info, T_PlayedCall(calls, 1223))
    ask(line, how := "") {
        if (how != RunWaitWithBoxes)
            return { done: false, error: "another way to start" }
        return AskForRights(StrReplace(line, A_ScriptFullPath, missing), (command, folder) => RunWaitWithBoxes(command, folder, starts))
    }
    got := T_AfterAsking(ask)
    Eq(got.setting " " T_Told(got.log), "0 Run as Administrator could not be turned on, because minimize-to-tray could not restart as administrator. It is still off. Please try again.", "setting and notification after the switch")
    StrReplace(got.log, "TOLD ", , true, &notices)
    Eq(notices, 1, "notifications after the switch")
    Check(InStr(got.log, "ADMIN could not restart as administrator: error 2, " T_WindowsText(2) "`n"), "the log after the switch: <" got.log ">")
    Eq(got.box, "", "message box after the switch")
    Eq(got.start, "goes on, 1 2", "a start with the setting on, and its message")
    Eq(calls.Length, 0, "how often Windows is asked to start it")
}
Test_OnlyTheOwnFileMayBringBoxesOfWindows() {
    ; The protected copy never has the mark, and a box could hold up the uninstall, which has 60 s.
    ways := ""
    ask(line, how := "") {
        ways .= (how == "") ? "no wait" : (how == RunWaitWithBoxes) ? "with boxes" : "another way"
        ways .= ", " line "|"
    }
    pair := T_Pair("boxes"), T_Play(pair, "normal")
    AskPerson(false, ask), AskPerson(true, ask)
    Eq(ways, 'with boxes, "' A_ScriptFullPath '" /elevating ' ProcessExist() '|no wait, "' pair.protected '" /elevating|', "who is started how")
    places := ""
    Loop Parse FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`n", "`r" {
        line := RegExReplace(A_LoopField, "(^|\s);.*$")
        for name in ["RunWaitWithBoxes", "ShellStart", "ShellExecute"]
            if (InStr(line, name))
                places .= name "|"
    }
    Eq(places, "RunWaitWithBoxes|RunWaitWithBoxes|ShellStart|ShellStart|ShellExecute|", "AskPerson(), the function itself with its call of Windows, and nowhere else")
}
Test_FailedStepSaysSoToSomebody() {
    ; To the copy that waits by the exit code, else to the person as well. This process has normal rights, so the protected copy cannot be made.
    T_Play(T_Pair("failed step"), "normal")
    waits := WinGetPID(Victim("plain", 100, 100, "mtt waits for the step")[1])
    end := "", code := SetOwnerOfNewFiles()     ; the person is one that does not exist, so no real task is reached
    Check(code, "test setup: this process may give files to Administrators")
    if (!code)
        return
    said := T_Said(() => end := T_Ends(() => GoOnHere("make"), "the step does not end"))
    Eq(end, Format("0x{:X}", 0x20000000 + code), "exit code")
    Check(InStr(said, AdminText(2, code)), "message when nobody waits: " said)
    was := A_Args.Clone()
    try {
        A_Args.Push("/elevating", String(waits))
        Eq(T_Said(() => end := T_Ends(() => EndFailed(5), "the step does not end")), "", "message when somebody waits")
        Eq(end, "0x20000005", "exit code when somebody waits")
    } finally {
        A_Args.Length := was.Length
    }
}
T_Environment() {
    out := A_WorkingDir
    for name in ["SystemRoot", "windir", "ComSpec", "PATH", "TEMP", "TMP"]
        out .= "|" EnvGet(name)
    return out
}
Test_FirstLinesUseWindowsOwnValues() {
    ; The owner of new files is this account here: Administrators needs their rights.
    pair := T_Pair("first lines"), names := ["SystemRoot", "windir", "ComSpec", "PATH", "TEMP", "TMP"], was := Map(), folder := A_WorkingDir, before := T_Environment()
    for name in names
        was[name] := EnvGet(name)
    try {
        T_Play(pair, "normal"), whose.guarded := false
        Eq(FirstLines() " " (T_Environment() == before), "0 1", "answer and environment of a copy with the setting off")
        whose.guarded := true
        Check(FirstLines(), "with normal rights nobody gives new files to Administrators, and it says no error")
        Eq(T_Environment(), before, "environment after that error")
        for side, temp in Map("normal", A_WinDir, "protected", pair.place "\data") {
            for name in names
                EnvSet(name, T_SANDBOX "\from the person")
            SetWorkingDir(T_SANDBOX)
            T_Play(pair, side), whose.guarded := true
            Eq(FirstLines(UserSid()), 0, "answer, " side)
            system := SystemFolder()
            Eq(T_Environment(), A_WinDir "|" A_WinDir "|" A_WinDir "|" system "\cmd.exe|" system ";" A_WinDir ";" system "\Wbem|" temp "|" temp, "folder and environment, " side)
            Eq(A_Temp, temp, "AutoHotkey's own folder for temporary files, " side)
        }
        Eq(StrLower(SystemFolder()), StrLower(RegRead("HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion", "SystemRoot") "\system32"), "Windows' own system folder")
    } finally {
        for name in names
            EnvSet(name, was[name])
        SetWorkingDir(folder)
    }
}
Test_SourceOfAProtectedCopy() {
    pair := T_Pair("source"), T_Play(pair, "protected")
    Eq(SourceState(), "same", "the source as it was")
    FileAppend("x", pair.normal)
    Eq(SourceState(), "other", "one letter more in it")
    held := FileOpen(pair.normal, "r -rwd")
    Eq(SourceState(), "unknown", "nobody may read it now")
    held.Close()
    FileDelete(pair.normal)
    Eq(SourceState(), "gone", "it was deleted")
    DirDelete(pair.programs "\normal")
    Eq(SourceState(), "gone", "its folder, too")
    free := ""
    Loop Parse "ZYXWVUTSRQPONMLKJIHGFED"
        if (!DriveGetType(A_LoopField ":\") || DriveGetType(A_LoopField ":\") = "Unknown")
            free := A_LoopField
    Check(free != "", "test setup: every letter has a drive")
    for path in [free ":\minimize-to-tray\minimize-to-tray.exe", "nonsense"] {
        T_File(pair.place "\source.txt", path)
        Eq(SourceState(), "unknown", "a source on a drive that is not there: " path)
    }
    FileDelete(pair.place "\source.txt")
    Eq(SourceState(), "unknown", "no source.txt")
}
Test_SettingOfAnUninstalledApp() {
    root := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist(), key := SettingsKey("app", root), open := false
    try {
        Eq(SettingState(root), "on", "nothing there at all, as when the person's registry is not loaded")
        RegWrite(1, "REG_DWORD", root "\Software\something else", "x")
        Eq(SettingState(root), "gone", "no key of the app")
        RegWrite("dark", "REG_SZ", key, "Theme")
        Eq(SettingState(root), "off", "the app's key without the value")
        for value, wanted in Map(0, "off", 1, "on") {
            RegWrite(value, "REG_DWORD", key, "RunAsAdmin")
            Eq(SettingState(root), wanted, "the value " value)
        }
        T_KeyRights(StrReplace(key, "HKEY_CURRENT_USER\"), "D:(D;;KR;;;WD)(A;;KA;;;WD)"), open := true     ; nobody may read it
        Eq(SettingState(root), "on", "a key that nobody may read")
    } finally {
        if (open)
            T_KeyRights(StrReplace(key, "HKEY_CURRENT_USER\"), "D:(A;;KA;;;WD)")
        try RegDeleteKey(root)
    }
}
Test_QuestionAboutTheSourceComesOnce() {
    pair := T_Pair("question"), T_Play(pair, "protected"), note := pair.place "\data\asked.txt"
    whose.adminRoot := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
    question(path) => "The minimize-to-tray this administrator copy was made from is no longer there: " path ". Remove the administrator copy, too?"
    try {
        T_Setting(1)
        for path in [pair.normal, "D:\another\minimize-to-tray.exe"] {
            T_File(pair.place "\source.txt", path)
            Check(InStr(said := T_Said(AskAboutSource, 7), question(path)), "question about " path ": " said)
            Eq(T_Said(AskAboutSource, 7), "", "asked again about " path)
            Eq(FileRead(note, "UTF-8") " " RunAsAdminIn(whose.adminRoot), path " 1", "noted, and the setting after a No")
        }
        T_File(pair.place "\source.txt", pair.normal)
        end := ""
        said := T_Said(() => end := T_Ends(AskAboutSource, "the app does not end after a Yes"), 6)
        Eq(end " " RunAsAdminIn(whose.adminRoot), "0x0 0", "end and setting after a Yes")
        Check(InStr(said, question(pair.normal)) && InStr(said, AdminText("3, off", 0, pair.normal)), "question and message: " said)
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
}
Test_ProtectedCopyWithTheSettingOffStartsTheSource() {
    ; Windows gives a program with normal rights no such task, so here the start fails, and the message shows the try.
    pair := T_Pair("leaves"), T_Play(pair, "protected")
    tried := AdminText(2)
    Check(InStr(said := T_Said(() => LeaveAtOnce(true)), tried), "no try to start the source: " said)
    Eq(T_Said(() => LeaveAtOnce(false)), "", "a try after the app was uninstalled")
    source := T_Copy(pair.normal, pair.normal)
    Eq(T_Said(() => LeaveAtOnce(true)), "", "a try while the source runs")
    T_EndCopy(source)
    FileDelete(pair.normal)
    Eq(T_Said(() => LeaveAtOnce(true)), "", "a try without a source")
}
Test_OtherCopiesOfAProtectedOne() {
    pair := T_Pair("others"), link := pair.programs "\link", T_Play(pair, "protected")
    T_Junction(link, pair.programs "\normal")
    try {
        Eq(OtherCopyRuns(false) " " OtherCopyRuns(true), "0 0", "nobody there: a protected copy, the source")
        starting := WinGetPID(VictimOf(pair.protected, "plain", 100, 100, ["mtt stands for one that starts"])[1])
        WinSetTitle(pair.protected, "ahk_class AutoHotkey ahk_pid " starting)
        Eq(OtherCopyRuns(false), 0, "a protected copy that has not come that far")
        second := T_Copy(pair.protected, pair.protected)
        Eq(OtherCopyRuns(false) " " OtherCopyRuns(true), "1 0", "beside another protected copy")
        T_EndCopy(second)
        liar := T_Copy(pair.normal, A_AhkPath)
        Eq(OtherCopyRuns(true), 0, "a program that only has the source's path as its title")
        T_EndCopy(liar)
        source := T_Copy(link "\minimize-to-tray.exe", link "\minimize-to-tray.exe")
        Eq(OtherCopyRuns(false) " " OtherCopyRuns(true), "0 1", "the source, opened through a link")
        T_EndCopy(source)
    } finally {
        try DirDelete(link)
    }
}
Test_SourceOnAShareIsFound() {
    ; No share here: this is about the texts. The probe starts a program from a share and from a mapped drive.
    wanted := "\\NAS\Apps\minimize-to-tray\minimize-to-tray.exe", inner := "\nas\apps\Minimize-To-Tray\minimize-to-tray.exe"
    for path in ["\Device\Mup" inner, "\Device\Mup\;LanmanRedirector\;Z:0000000000012345" inner, "\Device\LanmanRedirector\;Z:0000000000012345" inner, "\Device\LanmanRedirector" inner]
        Eq(IsProgram(SharePath(path), wanted), true, "found: " path)
    for path in ["\Device\Mup\nas\other\minimize-to-tray\minimize-to-tray.exe", "\Device\Mup\nas2\apps\minimize-to-tray\minimize-to-tray.exe"]
        Eq(IsProgram(SharePath(path), wanted), false, "found: " path)
    for path in ["C:\Device\Mup\a.exe", "\Device\HarddiskVolume9\a.exe", "\\nas\apps\a.exe", ""]
        Eq(SharePath(path), path, "a path that is left as it is")
    w := Victim("plain", 100, 100, "mtt with a path")[1]
    Eq(StrLower(ProgramPath(WinGetPID(w))), StrLower(RealPath(A_AhkPath)), "program of a process")
    Eq(ProgramPath(0x7FFFFFF0), "", "program of no process")
}
Test_ProtectedCopyWithoutRightsPassesOn() {
    pair := T_Pair("passes on"), T_Play(pair, "protected"), was := A_Args.Clone(), started := ""
    note(program, line) {
        started := program " with " line
    }
    fails(code) => ((*) => T_Fails(code))
    try {
        Eq(T_Said(() => PassOn(note)), "", "message")
        Eq(started, pair.normal ' with "' pair.normal '"', "started")
        A_Args.Push("/elevating", "4711")
        PassOn(note)
        Eq(started, pair.normal ' with "' pair.normal '" /elevating', "started after Windows was asked")
        for code in [2, 3] {
            failing := fails(code)
            Check(InStr(said := T_Said(() => PassOn(failing)), AdminText(3, 0, pair.normal)), "message for error " code ": " said)
        }
        Check(InStr(said := T_Said(() => PassOn(fails(5))), AdminText(2, 5)), "message for error 5: " said)
        FileDelete(pair.place "\source.txt")
        Check(InStr(said := T_Said(() => PassOn(note)), AdminText(2, 2)), "message without source.txt: " said)
    } finally {
        A_Args.Length := was.Length
    }
}
Test_TaskOfANormalStartSaysExactlyThis() {
    task := NormalTask(T_Sid(), "C:\a folder\a.exe", "/one two"), action := task.Actions.Item[1]
    Eq(task.Principal.UserId " " task.Principal.LogonType " " task.Principal.RunLevel, T_Sid() " 3 0", "account, only when logged on, normal rights")
    Eq(task.Triggers.Count " " task.Actions.Count, "0 1", "triggers and actions")
    Eq(action.Path "|" action.Arguments "|" action.WorkingDirectory, "C:\a folder\a.exe|/one two|" A_WinDir, "program, arguments, folder")
    Eq(task.Settings.Priority " " task.Settings.ExecutionTimeLimit " " (task.Settings.DisallowStartIfOnBatteries ? 1 : 0) " " (task.Settings.StopIfGoingOnBatteries ? 1 : 0), "4 PT0S 0 0"
        , "priority, time limit, kept from starting and stopped on battery")
}
Test_NormalStartLeavesNoTask() {
    ; With a list of rights that a normal program may give (the real one: a probe of its own).
    global T_AtExit
    whose.sid := UserSid(), name := "minimize-to-tray-test-" whose.sid, own := (*) => ""
    Eq(StartNormal("test", T_SANDBOX "\no such program.exe", , own) " " TaskIsThere(name), "2 0", "a program that is not there: answer, task")
    Eq(StartNormal("test", A_ComSpec, "/d /c exit 7", own) " " TaskIsThere(name), "0 0", "a program that ends at once: answer, task")

    ; Somebody closes this copy while the task is made: the end waits until it is gone.
    seen := ""
    closes(*) {
        PostMessage(0x0010, 0, 0, , A_ScriptHwnd)       ; WM_CLOSE
        return ""
    }
    T_AtExit := () => seen .= TaskIsThere(name) ? "there" : "gone"
    T_Ends(() => StartNormal("test", A_AhkPath, '"' T_VICTIM '" plain 100 100 "mtt started by a task"', closes), "no end after the start")
    T_AtExit := 0
    Check(T_Wait(() => WinExist("mtt started by a task"), "the program does not come"), "the program")
    T_Pids.Push(WinGetPID("mtt started by a task"))
    Eq(seen, "gone", "the task when this copy ends")
}
Test_TextsAboutTheSource() {
    path := "C:\a <b>\minimize-to-tray.exe"
    Eq(AdminText(3, 0, path), "The minimize-to-tray this copy was made from is no longer there: " path, "message 3")
    Eq(AdminText("3, off", 0, path), "The minimize-to-tray this copy was made from is no longer there: " path " The administrator copy closes now and is removed.", "message 3 while turning off")
    Eq(AdminText(1, "the step ended."), "Run as Administrator could not be set up, so minimize-to-tray runs with normal rights. Windows says: the step ended.", "message 1 with words")
}
Test_OnlyTheCopyThatMakesTheProtectedOneLeavesLockAndList() {
    ; Two elevated copies with the setting on: one where everything of the person is elevated, which is as with
    ; the setting off, and one that makes the protected copy.
    global whose, runAsAdminState
    was := whose, lock := APP_DATA_DIR "\start.lock"
    w := Victim("plain", 100, 100, "mtt hidden by an elevated copy 1", "mtt hidden by an elevated copy 2")
    try {
        for words, wanted in Map("elevated on all", "1 1", "elevated on", "0 0") {
            whose := T_Decide(words), whose.folder := "", whose.root := whose.adminRoot := was.root, runAsAdminState := 1
            try FileDelete(lock)
            Check(!FileExist(lock), "test setup: the lock of the copy before")
            ReplaceRunningCopy()
            HideAndStash(w[A_Index])
            Eq((FileExist(lock) ? 1 : 0) " " (SavedHwnds().Has(w[A_Index]) ? 1 : 0), wanted, "lock and list of '" words "'")
            Eq(T_Marks(w[A_Index]), "mark and holder", "the window of '" words "'")
        }
    } finally {
        whose := was
    }
}
Test_QuestionClosesWhenAnotherCopyTakesOver() {
    ; A message box stands above whatever opened it, so a timer does what happens while it is open.
    pair := T_Pair("question and hand-over"), T_Play(pair, "protected"), note := pair.place "\data\asked.txt"
    whose.adminRoot := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist(), whose.say := 8
    new := T_Copy(pair.normal, pair.normal), asked := 0, stays := false
    try {
        T_Setting(1), OwnNumber()
        SetTimer(TakeOver, 50)
        AskAboutSource()
        SetTimer(TakeOver, 0)
        Check(asked, "no question")
        Eq(stays, false, "the question stays open after the answer to the new copy")
        Eq(T_Prop(scriptGuiHwnd, "GivenTo"), new.window, "the answer to the new copy")
        Eq((FileExist(note) ? 1 : 0) " " RunAsAdminIn(whose.adminRoot), "0 1", "noted as asked, and the setting, without an answer of the person")
        Eq(T_Said(AskAboutSource, 7), "", "a question while the tray is with the other copy")
        said := T_Said(() => (T_EndCopy(new), T_Wait(() => FileExist(note), "no question after the hand-over was taken back")), 7)
        Check(InStr(said, AdminText(8, 0, pair.normal)), "question after that: " said)
    } finally {
        SetTimer(TakeOver, 0)
        try RegDeleteKey(whose.adminRoot)
    }

    TakeOver() {
        if (!(box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())))
            return
        if (!asked) {
            asked := A_TickCount
            T_Post("HandOver.v1", new)
        } else if (A_TickCount - asked > 10000) {
            stays := true
            PostMessage(0x0111, 7, 0, , box)        ; WM_COMMAND, IDNO: the run has to go on
        }
    }
}
; Rows for the mend of the hand-over.
T_NormalRights() {
    ; Elevated, such a row would make the real task that removes a protected copy.
    Check(!A_IsAdmin, "test setup: this row needs normal rights; with administrator rights it would make the real removal task")
    return !A_IsAdmin
}
T_Lower(pid) {
    ; This program has less than normal rights from here on, as one in a browser's sandbox.
    process := DllCall("OpenProcess", "UInt", 0x400, "Int", 0, "UInt", pid, "Ptr"), token := 0      ; PROCESS_QUERY_INFORMATION
    DllCall("advapi32\OpenProcessToken", "Ptr", process, "UInt", 0x88, "Ptr*", &token)              ; TOKEN_ADJUST_DEFAULT, TOKEN_QUERY
    DllCall("advapi32\ConvertStringSidToSidW", "Str", "S-1-16-4096", "Ptr*", &level := 0)
    label := Buffer(16, 0)                                  ; TOKEN_MANDATORY_LABEL
    NumPut("Ptr", level, label), NumPut("UInt", 0x20, label, 8)      ; SE_GROUP_INTEGRITY
    good := DllCall("advapi32\SetTokenInformation", "Ptr", token, "Int", 25, "Ptr", label, "UInt", 16 + DllCall("advapi32\GetLengthSid", "Ptr", level, "UInt"))
    DllCall("LocalFree", "Ptr", level), DllCall("CloseHandle", "Ptr", token), DllCall("CloseHandle", "Ptr", process)
    Check(good && RightsOf(pid) == 0x1000, "test setup: the program still has normal rights")
}
Test_HideThatIsSlowGivesWayToAnotherCopy() {
    ; The window's program answers the question whether it is frozen only after a while, and just before that the
    ; other copy's question arrives (victim.ahk).
    pair := T_Pair("mend 1"), T_Play(pair, "normal")
    w := Victim("frame", 100, 100, "mtt slow to answer")[1]
    SetRunAsAdmin(1)
    new := T_Copy(pair.protected, pair.protected), was := A_IsCritical
    DllCall("SetPropW", "Ptr", w, "Str", "mtt-test-main", "Ptr", A_ScriptHwnd), DllCall("SetPropW", "Ptr", w, "Str", "mtt-test-from", "Ptr", new.window)
    HideAndStash(w)
    Eq(A_IsCritical, was, "this thread can be interrupted again")
    T_Wait(() => T_Prop(scriptGuiHwnd, "GivenTo") == new.window, "no answer for the new copy")
    Eq(DllCall("GetPropW", "Ptr", w, "Str", "mtt-test-from", "Ptr"), 0, "test setup: the program was not asked")
    Eq(Visible(w) " " Tracked() " " T_Icons() " " T_Marks(w), "1 0 0 none", "visible, windows in the tray, icons, marks")
}
Test_HiddenWindowStaysWithTheCopyThatTookIt() {
    ; The other copy asks, takes the window and says DONE as soon as it is hidden. This one stays as the rest.
    if (!T_NormalRights())
        return
    pair := T_Pair("mend 2"), T_Play(pair, "protected"), taken := false
    whose.adminRoot := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
    w := Victim("plain", 100, 100, "mtt taken at once")[1], shut := Victim("plain", 500, 100, "mtt that stays here")[1]
    try {
        T_Setting(1)
        HideAndStash(shut), T_ShutProcess(WinGetPID(shut))
        new := T_Copy(pair.normal, pair.normal)
        SetTimer(TakeIt, 10)
        was := A_IsCritical
        HideAndStash(w)
        Eq(A_IsCritical, was, "this thread can be interrupted again")
        T_Wait(() => taken, "test setup: the window was not hidden")
        Eq(Visible(w) " " T_Prop(w, "Holder") " " Tracked() " " IsObject(restCopy), "0 4711 1 1", "visible, its number, windows in the tray, the rest copy")
    } finally {
        SetTimer(TakeIt, 0)
        try RegDeleteKey(whose.adminRoot)
    }

    TakeIt() {
        if (taken || Visible(w) || HwndToGroup(w) == "")
            return
        taken := true
        OnHandOver(new.window, 0, 0, 0)
        T_Takes(new, w)
        OnHandOverDone(new.window, 0, 0, 0)
        SetTimer(LookAtSetting, 0)
    }
}
Test_WindowWithoutAMarkKeepsItsRecord() {
    ; Windows refuses the mark on a window of an elevated program. The new copy has marked the second one meanwhile.
    global T_Exits
    pair := T_Pair("mend 3"), T_Play(pair, "normal"), SetRunAsAdmin(1)
    w := Victim("plain", 100, 100, "mtt nobody marked", "mtt marked by the new copy", "mtt marked by this one")
    for hwnd in w
        HideAndStash(hwnd)
    for entry in HiddenState_Records() {
        if (entry.hwnd != w[3])
            UnmarkWindow(entry.hwnd), entry.DeleteProp("marked")
    }
    new := T_Copy(pair.protected, pair.protected)
    if (!T_Asks(new))
        return
    T_SetProp(w[2], "Hidden", 20260102030405), T_Takes(new, w[2], w[3])
    T_Exits := 0
    T_Post("Done.v1", new)
    T_Ending(1, "this copy does not end after DONE")
    Eq(T_SavedList(), String(w[1]), "records after DONE")
}
Test_OfferedWindowsHaveTheMark() {
    ; A protected copy writes no list, and the copy before it forgets its records at DONE. Then the question is still
    ; open when a normal copy asks.
    pair := T_Pair("mend 4"), T_Play(pair, "protected")
    w := [Victim("plain", 100, 100, "mtt offered 1")[1], Victim("plain", 500, 100, "mtt offered 2")[1]], list := []
    for hwnd in w {
        WinHide(hwnd)
        list.Push(EntryFromWindow(hwnd))
        list[A_Index].hiddenAt := "2026-01-02T03:04:05Z"
    }
    Check(HiddenState_AtomicWrite(JsonEncodeHiddenState(list)), "test setup: the file was not written")
    T_ShutProcess(WinGetPID(w[2]))
    T_NewStart()
    Eq(T_Offered(w), "1 2", "windows in the dialog")
    for i, hwnd in w
        Eq(T_Prop(hwnd, "Holder") " " T_Prop(hwnd, "Hidden"), OwnNumber() " 20260102030405", "number and time on window " i)
    new := T_Copy(pair.normal, pair.normal)
    if (!T_Asks(new))
        return
    Eq(T_Prop(w[1], "Kept") " " T_Prop(w[2], "Kept") " " Tracked() " " T_Icons() " " HwndToGroup(w[1]), "0 " A_ScriptHwnd " 1 1 ", "Kept on both, windows in the tray, icons after the answer")
    T_Takes(new, w[1])
    T_EndCopy(new)
    T_Wait(() => !IsObject(handOver), "this copy does not notice that the new one is gone")
    Eq(T_Offered(w) " " T_Prop(w[1], "Holder") " " Tracked() " " T_Prop(w[2], "Kept"), "1 " OwnNumber() " 1 0", "dialog, number on its window, tray, Kept after the new copy has gone")
}
Test_RestCopyAnswersNobodyWithLessRights() {
    ; In use the rest has administrator rights and a program that the person starts has not. Here everything has
    ; normal rights, so the one with less has less than that.
    if (!T_NormalRights())
        return
    pair := T_Pair("mend 5")
    try {
        T_BecomeRest(pair, "mtt of the rest")
        less := T_Copy(pair.protected, pair.protected), silent := T_Copy(pair.protected, pair.protected), next := T_Copy(pair.protected, pair.protected)
        T_Lower(less.pid), T_ShutProcess(silent.pid)
        T_Post("HandOver.v1", less), T_Post("HandOver.v1", silent)
        T_Asks(next)
        Eq(IsObject(handOver) ? handOver.pid : 0, next.pid, "process that got the answer")
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
}
Test_DoneOfACopyThatIsGoneIsNotTaken() {
    pair := T_Pair("mend 6"), T_Play(pair, "normal"), SetRunAsAdmin(1)
    HideAndStash(Victim("plain", 100, 100, "mtt after a late DONE")[1])
    new := T_Copy(pair.protected, pair.protected)
    if (!T_Asks(new))
        return
    late() {
        Critical("On")          ; this copy does not look for the new one before DONE
        T_EndCopy(new)
        OnHandOverDone(new.window, 0, 0, 0)
    }
    Eq(T_Ends(late, "no end and no going on"), "goes on", "after DONE of a copy that is gone")
    T_Wait(() => !IsObject(handOver), "this copy does not notice that the new one is gone")
    Eq(Tracked() " " T_Icons(), "1 1", "windows in the tray and icons after that")
}
Test_ForeignWindowWithTheSameHandleIsLeftAlone() {
    ; Windows gives a handle again only by chance, so here the record names another process.
    pair := T_Pair("mend 7"), T_Play(pair, "normal"), SetRunAsAdmin(1)
    w := Victim("plain", 100, 100, "mtt with a handle used again", "mtt as it was")
    HideAndStash(w[1]), HideAndStash(w[2])
    new := T_Copy(pair.protected, pair.protected)
    if (!T_Asks(new))
        return
    for entry in handOver.given {
        if (entry.hwnd == w[1])
            entry.pid := ProcessExist()
    }
    T_EndCopy(new)
    T_Wait(() => !IsObject(handOver), "this copy does not notice that the new one is gone")
    Eq((HwndToGroup(w[1]) == "" ? "not taken" : "taken") ", " (HwndToGroup(w[2]) == "" ? "not taken" : "taken") " " Visible(w[1]), "not taken, taken 0", "both windows, and whether the first one is visible")
}
Test_NoMarkNoHideWithoutAList() {
    pair := T_Pair("mend 8"), T_Play(pair, "protected"), was := A_IsCritical
    w := Victim("plain", 100, 100, "mtt without a mark")[1]
    refused(entry) => entry.DeleteProp("marked")        ; as MarkWindow() when Windows refuses the mark
    said := T_RescueLog(() => HideAndStash(w, refused))
    Eq(Visible(w) " " Tracked() " " T_Icons() " " T_Marks(w), "1 0 0 none", "visible, windows in the tray, icons, marks")
    Check(InStr(said, "Windows refused to hide a window"), "nobody is told: " said)
    Eq(A_IsCritical, was, "this thread can be interrupted again")
    T_Play(pair, "normal"), SetRunAsAdmin(1)
    HideAndStash(w, refused)
    Eq(Visible(w) " " Tracked() " " SavedHwnds().Has(w), "0 1 1", "visible, tray and record in a copy that writes the list")
}
Test_FolderStaysForTheNextProtectedCopy() {
    ; The setting goes off after DONE and before the end of the rest. With normal rights Windows refuses the task, and the
    ; log says so: that is how this row sees the try.
    if (!T_NormalRights())
        return
    pair := T_Pair("mend 9")
    try {
        w := T_BecomeRest(pair, "mtt that goes on")
        next := T_Copy(pair.protected, pair.protected)
        if (!T_Asks(next))
            return
        T_Takes(next, w[1])
        T_Post("Done.v1", next)
        T_Ending(1, "the rest does not end after DONE")
        T_Setting(0)
        said := T_DiagLog(() => T_Exit("Exit"))
        Check(T_RemovalHasEnded() && FileExist(pair.place "\source.txt"), "a removal runs under the next protected copy")
        Check(InStr(said, "REST the task"), "no try to make the task for the next logon: " said)
        T_Wait(T_RemovalHasEnded, "test setup: a removal still runs")
    } finally {
        try RegDeleteKey(whose.adminRoot)
    }
}
; Rows for what a copy with administrator rights may touch, and for turning the setting on.
T_TriesTo(action) {
    ; 0, or the number of the error.
    try action()
    catch as e
        return (e is OSError && e.Number) ? e.Number : 1359
    return 0
}
Test_OnlyThePersonsOwnFileIsRead() {
    ; Through a link, or with a second name, a file counts as not there. A copy without guard reads all of them.
    folder := T_Programs("rule " Chr(0xE4)), real := folder "\real", link := folder "\link", text := "a text with " Chr(0xE4)
    DirCreate(real)
    own := T_File(real "\own.txt", ""), FileDelete(own), FileAppend(text, own, "UTF-8")
    twice := T_File(real "\twice.txt", text)
    Check(DllCall("CreateHardLinkW", "Str", real "\second.txt", "Str", twice, "Ptr", 0), "test setup: no second name")
    T_Junction(link, real)
    try {
        for guarded in [true, false] {
            whose.guarded := guarded
            for path, wanted in Map(own, 0, StrUpper(own), 0, link "\own.txt", 2, twice, 2, real "\second.txt", 2)
                Eq(T_TriesTo(ReadText.Bind(path)), guarded ? wanted : 0, "error for " StrReplace(path, folder "\") ", guarded " guarded)
            Eq(T_TriesTo(ReadText.Bind(real "\none.txt")), 2, "error for a file that is not there, guarded " guarded)
            Eq(LTrim(ReadText(own), Chr(0xFEFF)), text, "what is read, guarded " guarded)
        }
        whose.guarded := true
        held := OpenPersons(own, 0)
        Eq(T_TriesTo(() => FileRead(own)), 32, "error for another reader while it is held as a lock")
        held.Close()
        Eq(T_TriesTo(() => FileRead(own)), 0, "error after that")
    } finally {
        whose.guarded := false
        try DirDelete(link)
    }
}
Test_ListBehindALinkIsNotThere() {
    global HIDDEN_STATE_FILE
    folder := T_Programs("list"), link := folder "\link", stateFile := HIDDEN_STATE_FILE
    DirCreate(folder "\real")
    T_File(folder "\real\hidden.json", JsonEncodeHiddenState([{ hwnd: 5, pid: 6, procName: "a.exe", procPath: "C:\a.exe", appPath: "C:\a.exe", title: "t", hiddenAt: "" }]))
    T_Junction(link, folder "\real")
    try {
        whose.guarded := true
        for place, wanted in Map("real", "1 1", "link", "0 1") {
            HIDDEN_STATE_FILE := folder "\" place "\hidden.json"
            found := HiddenState_Read(&complete)
            Eq(found.Length " " complete, wanted, "records, and whether that is all: " place)
        }
    } finally {
        HIDDEN_STATE_FILE := stateFile, whose.guarded := false
        try DirDelete(link)
    }
}
Test_ListIsReadWhileItIsReplaced() {
    ; Another program replaces the file as fast as it can, as a normal copy does it now and then.
    global HIDDEN_STATE_FILE
    folder := T_Programs("replaced"), stateFile := HIDDEN_STATE_FILE, writer := folder "\writer.ahk"
    text := JsonEncodeHiddenState([{ hwnd: 5, pid: 6, procName: "a.exe", procPath: "C:\a.exe", appPath: "C:\a.exe", title: "t", hiddenAt: "" }])
    T_File(folder "\hidden.json", text)
    FileAppend("#NoTrayIcon`ntext := FileRead(A_Args[1] '\hidden.json', 'UTF-8')`nwhile (!FileExist(A_Args[1] '\end')) {`n    try FileDelete(A_Args[1] '\new')`n"
        . "    FileAppend(text, A_Args[1] '\new', 'UTF-8')`n    DllCall('MoveFileExW', 'Str', A_Args[1] '\new', 'Str', A_Args[1] '\hidden.json', 'UInt', 1)`n}`n", writer, "UTF-8")
    try {
        whose.guarded := true, HIDDEN_STATE_FILE := folder "\hidden.json"
        Run('"' A_AhkPath '" "' writer '" "' folder '"', , , &pid)
        T_Pids.Push(pid)
        T_Wait(() => FileExist(folder "\new"), "test setup: the writer does not start")
        missed := 0, whole := 0
        Loop 300 {
            found := HiddenState_Read(&complete)
            missed += (complete && found.Length != 1), whole += (complete && found.Length == 1 && found[1].hwnd == 5)
        }
        Eq(missed, 0, "times that the list counted as empty")
        Check(whole, "the list was never read with its window")
    } finally {
        FileAppend("", folder "\end")
        HIDDEN_STATE_FILE := stateFile, whose.guarded := false
    }
}
T_FilesIn(folder) {
    list := ""
    Loop Files folder "\*", "FDR"
        list .= A_LoopFilePath " " A_LoopFileSize " " A_LoopFileTimeModified "`n"
    return Sort(list)
}
Test_GuardedCopyWritesNothingOfThePersons() {
    global DIAG_LOG_FILE
    pair := T_Pair("eight places"), suitesLog := DIAG_LOG_FILE
    old := APP_DATA_DIR "\update-check-1.txt"
    FileAppend("ok", old), FileSetTime(DateAdd(A_Now, -2, "Days"), old)
    T_StandInHelper('FileAppend("ok", A_Args[1])')
    try {
        for side in ["protected", "normal"] {
            T_Play(pair, side), whose.guarded := true
            DIAG_LOG_FILE := LogFile("tray-diag.log")       ; as DiagInit() does: the suite's own log lies in the person's folder
            try FileDelete(APP_DATA_DIR "\start.lock")
            before := T_FilesIn(APP_DATA_DIR)
            ReplaceRunningCopy()
            LogRescue("a line")
            HiddenState_Save([T_Record(5)])
            Eq(RunUpdateHelper("check", "", (*) => 0), false, side ": the helper was started")
            ShowWindowsBeforeUninstall()
            Eq(T_FilesIn(APP_DATA_DIR), before, side ": the person's folder")
            wanted := (side = "protected") ? pair.place "\data\" : ""
            Eq(LogFile("tray-diag.log"), wanted == "" ? "" : wanted "tray-diag.log", side ": the other log")
            if (wanted != "") {
                Check(InStr(FileRead(wanted "rescue.log", "UTF-8"), "a line"), "a protected copy has no log of its own")
                written := FileExist(wanted "tray-diag.log") ? FileRead(wanted "tray-diag.log", "UTF-8") : ""
                Check(InStr(written, "UPDATE-CHECK failed: updater-helper.exe is not there`n"), "a protected copy does not say in its own log that the helper is missing: <" written ">")
            }
        }
    } finally {
        DIAG_LOG_FILE := suitesLog
        T_RemoveHelper()
        try FileDelete(old)
        T_ForgetRecords()
    }
    ; The start itself cannot be run here, so look in the source.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(InStr(code, "    if (!whose.guarded)`n        try DirCreate(APP_DATA_DIR), DeleteOldAnswerFiles()`n"), "the start makes the folder or deletes old answers")
    Check(InStr(code, "ReadText(ApplyAnswerFile())") && InStr(code, "`n        if (!whose.guarded)         `; it writes and deletes nothing there`n            try FileDelete(ApplyAnswerFile())`n")
        && !InStr(code, "FileRead(ApplyAnswerFile()"), "the start reads the answer about an installation without the rule for the person's files, or deletes it")
}
Test_WayToAFileIsHeld() {
    folder := T_Programs("held"), link := folder "\link", deep := folder
    DirCreate(folder "\a\b")
    path := T_File(folder "\a\b\file.txt", "text")
    T_Junction(link, folder "\a")
    Loop 6 {
        deep .= "\" T_Repeat("x", 50)
        DllCall("CreateDirectoryW", "Str", "\\?\" deep, "Ptr", 0)
    }
    try {
        held := HoldPath(path)
        Eq(held.Length, StrSplit(path, "\").Length - 1, "folders and file held")
        Check(T_TriesTo(() => DirMove(folder "\a", folder "\moved", "R")), "a folder on the way got another name meanwhile")
        Check(T_TriesTo(() => FileDelete(path)), "the file was deleted meanwhile")
        Eq(FileRead(path) " " T_TriesTo(() => T_File(folder "\a\b\new.txt", "new")), "text 0", "reading, and another file in the folder")
        Release(held)
        Eq(T_TriesTo(() => DirMove(folder "\a", folder "\moved", "R")), 0, "error for another name after that")
        DirMove(folder "\moved", folder "\a", "R")
        Release(HoldPath(StrUpper(path))), Release(HoldPath(deep))
        for way, wanted in Map(link "\b\file.txt", 681, link, 681, folder "\a\none\file.txt", 2, "\\localhost\share\a.exe", 50, "\\?\" path, 50, SubStr(path, 1, 2) "file.txt", 50, "", 50)
            Eq(T_TriesTo(HoldPath.Bind(way)), wanted, "error for " StrReplace(way, folder "\"))
        Eq(IsProgram(link "\b\file.txt", path) " " IsProgram(path, StrUpper(path)), "0 1", "the same program through a link, and by its own path")
    } finally {
        try DirDelete(link)
        while (deep != folder) {
            DllCall("RemoveDirectoryW", "Str", "\\?\" deep)
            deep := RegExReplace(deep, "\\[^\\]+$")
        }
    }
}
T_Picture(icon) {
    ; The colors of an icon as text, so that two can be compared.
    info := Buffer(32, 0)                   ; ICONINFO (x64): the mask at 16, the colors at 24
    if (!icon || !DllCall("GetIconInfo", "Ptr", icon, "Ptr", info))
        return "none"
    bits := Buffer(65536, 0), size := DllCall("gdi32\GetBitmapBits", "Ptr", NumGet(info, 24, "Ptr"), "Int", bits.Size, "Ptr", bits)
    out := size ":"
    Loop size // 4
        out .= Format("{:x}", NumGet(bits, (A_Index - 1) * 4, "UInt")) " "
    for at in [16, 24]
        DllCall("gdi32\DeleteObject", "Ptr", NumGet(info, at, "Ptr"))
    return out
}
Test_IconsOfAGuardedCopy() {
    ; Never from the path that comes with the window, and from the window when its program cannot be opened.
    global Groups
    general := T_Picture(DllCall("LoadIconW", "Ptr", 0, "Ptr", 32512, "Ptr")), its := GetExeIcon(A_AhkPath), program := T_Picture(its)
    Check(program != general && program != "none", "test setup: the program has the general icon")
    w := Victim("plain", 100, 100, "mtt with an icon")[1], bare := Victim("frame", 500, 100, "mtt without an icon")[1]
    whose.guarded := true
    icon := GuardedIcon(w)
    Eq(T_Picture(icon) == program, true, "the icon of the window's own program")
    DllCall("DestroyIcon", "Ptr", icon)
    Check(RegisterTrayGroup(w, "mtt-test-list.exe", A_WinDir "\explorer.exe"), "test setup: no icon in the tray")
    Eq(T_Picture(Groups["mtt-test-list.exe"].hIcon) == program, true, "that icon, too, when a list names another program")
    T_ShutProcess(WinGetPID(w)), T_ShutProcess(WinGetPID(bare))
    icon := GuardedIcon(w)
    Check(icon && T_Picture(icon) != general, "no icon from the window itself: " (icon ? "the general one" : "none"))
    DllCall("DestroyIcon", "Ptr", icon)
    Check(DllCall("IsWindow", "Ptr", w) && T_Picture(GuardedIcon(w)) != "none", "the window has lost its icon")
    Check(RegisterTrayGroup(bare, "mtt-test-bare.exe", A_AhkPath), "test setup: no second icon in the tray")
    Eq(T_Picture(Groups["mtt-test-bare.exe"].hIcon) == general, true, "the general icon for a window that has none")
    whose.guarded := false
    Eq(T_Picture(GetExeIcon(A_AhkPath)) == program, true, "the icon as today")
    DllCall("DestroyIcon", "Ptr", its)
}
Test_FrameWhoseProgramIsUnknownIsHidden() {
    ; With normal rights Windows does not give the debug privilege, as if it did not help: then the title stands in.
    pair := T_Pair("frame"), T_Play(pair, "protected")
    Eq(SetDebugPrivilege(true) " " SetDebugPrivilege(false), "0 1", "the debug privilege on, and off")
    store := Victim("store", 100, 100, "mtt a frame")[1], other := Victim("plain", 500, 100, "mtt no frame")[1]
    T_ShutProcess(WinGetPID(store)), T_ShutProcess(WinGetPID(other))
    HideAndStash(store), HideAndStash(other)
    Eq(Visible(store) " " HwndToGroup(store) " " T_Marks(store), "0 mtt a frame mark and holder", "the frame: visible, its name in the tray, marks")
    Eq(Visible(other) " " HwndToGroup(other), "1 ", "another window whose program is unknown, as today")
    Eq(EntryFromWindow(store).procName, "mtt a frame", "the name when only the mark tells of it")
    whose.copyOf := ""
    Check(T_TriesTo(FramePath.Bind(store, WinGetPID(store))), "no error for the frame in a copy that is not protected")
}
T_AdminEntry() => DllCall("GetMenuState", "Ptr", A_TrayMenu.Handle, "UInt", 3, "UInt", 0x400, "UInt") & 3 ? "gray" : "free"        ; the fourth entry
Test_TurningOnGoesOnWithTheWindows() {
    global T_Exits
    pair := T_Pair("turn on"), T_Play(pair, "normal"), asked := 0, during := ""
    w := Victim("plain", 100, 100, "mtt stays in the tray")[1]
    HideAndStash(w)
    was := whose.Clone(), whose.sid := T_Sid()
    yes(line, how := "") {
        asked++
        ShowAbout()
        during := T_AdminEntry() " " aboutRunAsAdminCb.Enabled " " Tracked() " " T_Icons() " " A_IsSuspended
        HandleRunAsAdminToggle(false)           ; a second click
        CloseAbout()
        return { done: true, error: 0 }
    }
    Eq(T_AdminEntry(), "free", "test setup: the entry in the menu")
    SetRunAsAdmin(1)
    Eq(T_Ends(() => TurnOn(was, yes), "no end and no going on"), "goes on", "this copy after a Yes")
    SetTimer(LookForProtectedCopy, 0)           ; the row looks itself
    Eq(during, "gray 0 1 1 0", "during the question: entry, box in About, windows in the tray, icons, hotkeys off")
    Eq(asked " " IsRunAsAdminEnabled() " " Visible(w) " " Tracked() " " T_Marks(w) " " T_AdminEntry(), "1 1 0 1 mark and holder gray", "after it: questions, setting, window, tray, marks, entry")
    LookForProtectedCopy()
    Eq(T_AdminEntry(), "gray", "the entry while the protected copy is awaited")
    new := T_Copy(pair.protected, pair.protected)
    LookForProtectedCopy()
    whose.turningOn.since -= 60000
    LookForProtectedCopy()
    Eq(T_AdminEntry(), "gray", "the entry after a minute with the protected copy there")
    whose.turningOn.since := A_TickCount        ; so it is not the time that frees it below
    T_EndCopy(new)
    LookForProtectedCopy()
    Eq(T_AdminEntry() " " whose.turningOn, "free 0", "the entry when that one has ended without asking")
    whose.turningOn := { seen: false, since: A_TickCount - 60000 }, UpdateRunAsAdminUI(), LookForProtectedCopy()
    Eq(T_AdminEntry(), "free", "the entry when none came")
    late := T_Copy(pair.protected, pair.protected)
    T_Asks(late)
    Eq(Tracked() " " T_Marks(w), "0 mark and holder", "windows in the tray and marks after the question of a late one")
}
T_AsItWas(w) => FileRead(HIDDEN_STATE_FILE, "UTF-8") " " T_Marks(w) " " T_Prop(scriptGuiHwnd, "HandOver.v1") " " IsRunAsAdminEnabled() " " whose.root " " whose.adminRoot
    . " '" whose.folder "' " whose.persons " " whose.guarded " '" whose.sid "' " T_AdminEntry() " " T_Environment() " " DIAG_LOG_FILE " " RESCUE_LOG_FILE " " appImagePath " " appUpdateIconPath
Test_NoAndFailureGiveEverythingBack() {
    global whose
    if (!T_NormalRights())
        return
    keep := whose, w := Victim("plain", 100, 100, "mtt as it was before")[1]
    HideAndStash(w)
    try {
        for words in ["", "elevated"] {
            whose := T_Decide(words), whose.folder := ""
            before := T_AsItWas(w)
            for outcome in (words == "" ? [0, 5] : [""]) {
                was := whose.Clone(), reason := outcome
                Check(TakePersonsSetting(FindPerson(), words != ""), "test setup: the person")
                SetRunAsAdmin(1)
                Eq(T_Marks(w), "mark and holder", "test setup: marks with the setting on")
                whose.guarded := (words != "")      ; an elevated copy: here its first lines fail, since this process has normal rights
                said := T_Said(() => TurnOn(was, (*) => { done: false, error: reason }))
                Eq(T_AsItWas(w), before, "everything after " (words != "" ? "a failure of an elevated copy" : outcome ? "a failure" : "a No"))
                Check(outcome == 0 ? said == "" : InStr(said, AdminText("off again")), "message after " outcome ": " said)
            }
        }
    } finally {
        whose := keep
    }
}
Test_ElevatedCopyPreparesItselfAndGoesBack() {
    global DIAG_LOG_FILE, RESCUE_LOG_FILE, appImagePath, appUpdateIconPath
    pair := T_Pair("prepares"), T_Play(pair, "normal")
    kept := [DIAG_LOG_FILE, appImagePath, appUpdateIconPath, A_WorkingDir], values := Map(), before := T_Environment()
    for name in ["SystemRoot", "windir", "ComSpec", "PATH", "TEMP", "TMP"]
        values[name] := EnvGet(name)
    state() => DIAG_LOG_FILE "|" RESCUE_LOG_FILE "|" appImagePath "|" appUpdateIconPath "|" whose.guarded
    logs := state(), during := ""
    make(code) => ((*) => (during := T_Environment() "|" state(), code))
    try {
        whose.guarded := true
        Eq(MakeHere(make(5), UserSid()), 5, "answer after a failure")
        Eq(StrSplit(during, "|")[1] " " StrSplit(during, "|")[6], A_WinDir " " A_WinDir, "folder and TEMP during the work")
        Check(SubStr(during, -6) == "|||||1", "logs and pictures during the work: " during)
        Eq(T_Environment(), before, "environment after a failure")
        Eq(state(), logs, "logs, pictures and guard after a failure")
        whose.guarded := true
        Eq(MakeHere(make(0), UserSid()) " " whose.guarded, "0 1", "answer and guard when it is done")
        Eq(EnvGet("TEMP") " '" DIAG_LOG_FILE "'", A_WinDir " ''", "TEMP and log after that")
    } finally {
        for name, value in values
            EnvSet(name, value)
        SetWorkingDir(kept[4])
        DIAG_LOG_FILE := kept[1], appImagePath := kept[2], appUpdateIconPath := kept[3]
    }
}
Test_TurningOnInsideAProtectedCopy() {
    ; Its folder is not written, nothing starts, and the task that would remove the folder goes. The deletion is played,
    ; so no real task is touched. compiled is true here, as in the real app: what the compiled one does shows, too.
    if (!T_NormalRights())
        return
    pair := T_Pair("inside"), T_Play(pair, "protected"), source := pair.place "\source.txt", asked := "", answer := 5
    program := T_File(pair.programs "\program before", ""), FileDelete(program), FileCopy(pair.protected, program)
    remove(name) {
        asked .= name " "
        return answer
    }
    state() => (whose.guarded ? "guarded" : "not guarded") ", " whose.sid " " whose.adminRoot " " whose.persons ", " (whose.turningOn ? "waits" : "does not wait") ", " T_AdminEntry()
        . ", " FileRead(source, "UTF-8") ", " T_SameFile(pair.protected, program) ", " T_Names(pair.place) ", " RunningCopies(false).Length " copies"
    before := state()
    Check(InStr(before, "guarded, ") == 1 && InStr(before, "free, " pair.normal ", the same, data minimize-to-tray.exe source.txt, 0 copies"), "test setup: " before)
    for code, setting in Map(5, 0, 0, 1) {
        T_Play(pair, "protected")       ; with the guard again if it was lost: without it the app would open Windows' real question
        answer := code, asked := ""
        said := T_Said(() => HandleRunAsAdminToggle(1, remove, true))
        what := code ? "the task cannot be deleted" : "it is deleted"
        Eq(asked, T_Repeat("minimize-to-tray-remove-" T_Sid() " ", code ? 1 : 2), "what is to be deleted; " what)
        Eq(IsRunAsAdminEnabled(), setting, "the setting; " what)
        Eq(state(), before, "guard, place of the settings, entry, source.txt, program, files, other copies; " what)
        Check(code ? InStr(said, AdminText("off again", 5)) : said == "", "message; " what ": " said)
        SetRunAsAdmin(0)
    }
}
; Rows for the grades of step B.
Test_DownloadUnderWayDoesNotStartTheHelperElevated() {
    ; It began before the setting was turned on, and ends when this copy is guarded: neither a request nor its end starts the helper.
    global UpdateVersion := "9.9.9", T_Exits
    go := T_SANDBOX "\download may end", applied := T_SANDBOX "\helper applies", answers := 0
    T_StandInHelper('while (!FileExist("' go '"))`n    Sleep(20)`nFileAppend("ok``n9.9.9``nnotes", A_Args[1], "UTF-8-RAW")')
    T_File(A_ScriptDir "\apply", '#NoTrayIcon`nFileAppend("", "' applied '")`n')     ; what AutoHotkey runs when the helper is started with "apply"
    try {
        ShowUpdateDialog()
        Eq(RunUpdateHelper("check", "", Answered), 1, "test setup: one under way")
        whose.guarded := true
        Eq(RunUpdateHelper("check", "", Answered), 0, "the answer to another request while that one is under way")
        said := T_Said(UpdateNowFromDialog)
        Check(InStr(said, "The update helper could not be started:"), "message after a click on Update now: " said)
        Eq(updateGui.btnUpdate.Enabled " " updateGui.HasProp("installWanted"), "1 0", "Update now can be pressed, and nothing is to be installed")

        updateGui.installWanted := true, updateGui.btnUpdate.Enabled := false       ; as a click before that leaves it
        end := "", said := T_Said(() => end := T_Ends(Ends, "no end and no going on"))
        Eq(end " " answers, "goes on 1", "this copy after the end of the download, and how many answers came")
        Check(InStr(said, "could not be installed") && InStr(said, "The update helper could not be started:"), "message after the end of the download: " said)
        Eq((IsObject(updateGui) ? updateGui.btnUpdate.Enabled : "no dialog") " " (FileExist(applied) ? "applies" : "not started"), "1 not started", "Update now can be pressed, and the helper")
    } finally {
        T_File(go, "")
        whose.guarded := false
        CloseUpdateDialog()
        T_RemoveHelper()
        for path in [A_ScriptDir "\apply", go, applied, APP_DATA_DIR "\update-check-" ProcessExist() ".txt"]
            try FileDelete(path)
    }

    Answered(result) {
        answers++
        OnUpdateDownloaded(result)
    }
    Ends() {
        T_File(go, "")
        T_Wait(() => T_Exits || (answers && updateGui.btnUpdate.Enabled), "the end of the download was not noticed")
    }
}
Test_RemovalTaskThatComesBackKeepsTheSettingOff() {
    ; Another copy makes it while the setting is being turned on. All of it is played; no real task is touched.
    if (!T_NormalRights())
        return
    pair := T_Pair("removal task comes back"), T_Play(pair, "protected"), shown := "", answers := []
    remove(name) {
        shown .= IsRunAsAdminEnabled() " "
        return answers.RemoveAt(1)
    }
    for row in [[[0, 5], "0 1 ", 0], [[0, 0], "0 1 ", 1], [[5], "0 ", 0]] {
        answers := row[1], shown := "", what := "; deletion " A_Index
        T_Play(pair, "protected")
        said := T_Said(() => HandleRunAsAdminToggle(1, remove, true))
        Eq(shown, row[2], "the setting at each deletion" what)
        Eq(IsRunAsAdminEnabled(), row[3], "the setting afterwards" what)
        Check(row[3] ? said == "" : InStr(said, AdminText("off again", 5)), "message" what ": " said)
        SetRunAsAdmin(0)
    }
}
Test_NoDuringAHandOverTakesNothingBack() {
    ; Another copy has asked, too, and got a Yes there. Its protected copy asks this one for the windows while the question here is open.
    global DIAG_LOG_FILE, appImagePath, appUpdateIconPath
    pair := T_Pair("no meanwhile"), T_Play(pair, "normal"), w := Victim("plain", 100, 100, "mtt between two copies")[1]
    HideAndStash(w)
    for reason in [0, 5] {
        was := whose.Clone(), whose.sid := T_Sid(), new := T_Copy(pair.protected, pair.protected), why := reason, what := reason ? ", a failure" : ", a No"
        SetRunAsAdmin(1)
        said := T_Said(() => TurnOn(was, No))
        Eq(IsObject(handOver) " " IsRunAsAdminEnabled() " " (whose.turningOn ? "waits" : "free") " " whose.sid " '" said "'", "1 1 free " T_Sid() " ''", "hand-over, setting, entry, person and message" what)
        Eq(Visible(w) " " T_Marks(w), "0 mark and holder", "the window, which the other copy is taking" what)
        T_EndCopy(new)
        T_Wait(() => !IsObject(handOver), "this copy does not come back" what)
        Eq(IsRunAsAdminEnabled() " " T_AdminEntry() " " Tracked() " " Visible(w) " " T_Marks(w), "1 free 1 0 mark and holder", "setting, entry, tray, window and marks after that copy has ended" what)
        SetRunAsAdmin(0), whose.sid := was.sid
    }

    ; An elevated copy whose own part fails then: it stays guarded, as one that has done it.
    kept := [DIAG_LOG_FILE, appImagePath, appUpdateIconPath, A_WorkingDir], values := Map(), new := T_Copy(pair.protected, pair.protected)
    for name in ["SystemRoot", "windir", "ComSpec", "PATH", "TEMP", "TMP"]
        values[name] := EnvGet(name)
    try {
        SetRunAsAdmin(1), whose.guarded := true
        Eq(MakeHere(Fails, UserSid()) " " whose.guarded " " (EnvGet("TEMP") = A_WinDir) " '" DIAG_LOG_FILE "'", "5 1 1 ''", "an elevated copy: answer, guard, Windows' own environment, log")
    } finally {
        for name, value in values
            EnvSet(name, value)
        SetWorkingDir(kept[4])
        DIAG_LOG_FILE := kept[1], appImagePath := kept[2], appUpdateIconPath := kept[3], whose.guarded := false
        ResolveAppDataPaths()
    }

    No(line, how := "") {
        T_Asks(new)
        return { done: false, error: why }
    }
    Fails() {
        T_Asks(new)
        return 5
    }
}
Test_NoLeavesTheNumberWhileTheMarksStand() {
    ; The list cannot be written, so the marks stay after a No, and with them the number that keeps other copies away.
    global HIDDEN_STATE_FILE
    if (!T_NormalRights())
        return
    pair := T_Pair("no and no list"), T_Play(pair, "normal"), w := Victim("plain", 100, 100, "mtt with a mark that stays")[1], stateFile := HIDDEN_STATE_FILE
    HideAndStash(w)
    was := whose.Clone(), whose.sid := T_Sid()
    SetRunAsAdmin(1)
    HIDDEN_STATE_FILE := T_SANDBOX "\no such folder\hidden.json"
    try {
        T_Said(() => TurnOn(was, (*) => { done: false, error: 0 }))
        own := T_Prop(scriptGuiHwnd, "HandOver.v1")
        Eq(IsRunAsAdminEnabled() " " T_Marks(w), "0 mark and holder", "setting and marks")
        Check(own && T_Prop(w, "Holder") == own, "number on the window " T_Prop(w, "Holder") ", of this copy " own)
    } finally {
        HIDDEN_STATE_FILE := stateFile
    }
    for entry in HiddenState_Records()
        KeepRecord(entry)
    Eq(T_Marks(w) " " T_Prop(scriptGuiHwnd, "HandOver.v1"), "none 0", "marks and number once the list can be written")
}
Test_NothingInterruptsTheDebugPrivilege() {
    ; From switching on to switching off, and whatever goes wrong between; then as it was before.
    T_Play(T_Pair("privilege"), "protected"), seen := "", fails := ""
    store := Victim("store", 100, 100, "mtt a frame to ask for")[1], pid := WinGetPID(store)
    T_ShutProcess(pid)
    privilege(on) {
        seen .= (on ? "on" : "off") (A_IsCritical ? " alone, " : " with others, ")
        if (fails == (on ? "on" : "off"))
            throw Error("played")
        return true
    }
    try {
        for before in [0, 1] {
            for what in ["", "on", "off"] {
                Critical(before ? "On" : "Off")
                seen := "", fails := what
                path := FramePath(store, pid, privilege), after := A_IsCritical ? 1 : 0
                Critical("Off")
                Eq(path "|" seen after, "|on alone, off alone, " before, "path, what was done, critical afterwards; critical before " before ", failing: " (what == "" ? "nothing" : what))
            }
        }
    } finally {
        Critical("Off")
    }
}
Test_NoLinkIsFollowedToAProgram() {
    ; Not to the one that asks, and not to the one that is wanted. Two names of one file without a link are still the same program.
    folder := T_Programs("no link"), link := folder "\link", drive := T_FreeDrive() ":"
    DirCreate(folder "\a")
    path := T_File(folder "\a\file.exe", "text"), T_File(folder "\a\other.exe", "text")
    T_Junction(link, folder "\a")
    try {
        Check(DllCall("DefineDosDeviceW", "UInt", 0, "Str", drive, "Str", folder "\a"), "test setup: no drive letter for the folder")
        for row in [[path, StrUpper(path), 1], [path, link "\file.exe", 0], [link "\file.exe", path, 0], [link "\file.exe", link "\file.exe", 1]
            , [path, drive "\file.exe", 1], [drive "\file.exe", path, 1], [path, drive "\other.exe", 0], [path, folder "\a\none.exe", 0], [path, "", 0], ["", path, 0]]
            Eq(IsProgram(row[1], row[2]) ? 1 : 0, row[3], "the same program: '" StrReplace(row[1], folder) "' and '" StrReplace(row[2], folder) "'")
        Eq(T_TriesTo(() => DirMove(folder "\a", folder "\moved", "R")), 0, "error for another name of the folder: nothing is held after that")
    } finally {
        DllCall("DefineDosDeviceW", "UInt", 2, "Str", drive, "Ptr", 0)       ; DDD_REMOVE_DEFINITION
        try DirDelete(link)
    }
}
Test_MovedProgramMakesItsCopyAnew() {
    ; Its old folder leads to the new one. Whoever opens the program, by either way, is asked once, and the protected copy is made again.
    programs := T_Programs("moved away"), before := programs "\before", after := programs "\after", link := programs "\link"
    DirCreate(before), T_File(before "\me.exe", "my program")
    try {
        Eq(T_WriteCopy(programs, before "\me.exe"), "0 ", "test setup: the copy")
        T_Junction(link, before)
        Eq(T_IsMine(programs, before "\me.exe") ", " T_IsMine(programs, link "\me.exe"), "mine, mine", "nothing was moved: by its own path, and through a link")
        DirDelete(link), DirMove(before, after, "R"), T_Junction(before, after)
        Eq(T_IsMine(programs, after "\me.exe") ", " T_IsMine(programs, before "\me.exe"), "not mine, not mine", "after the move: by its new path, and by the old one")
        Eq(T_WriteCopy(programs, after "\me.exe"), "0 ", "answer when it is made again")
        Eq(FileRead(T_Place(programs) "\source.txt", "UTF-8"), after "\me.exe", "source.txt after that")
        Eq(T_IsMine(programs, after "\me.exe") ", " T_IsMine(programs, before "\me.exe"), "mine, mine", "then: by its new path, and by the old one")
    } finally {
        try DirDelete(link)
        try DirDelete(before)
        DirDelete(programs, true)
    }
}
Test_LoginTaskOfACopyOpenedThroughALinkIsLowered() {
    ; This process stands for an elevated copy in a normal folder: its title is the path through the link, and Windows knows it by the real
    ; one. MakeAndStart() asks the first question; SetLoginTask() does the rest. No real task is touched.
    pair := T_Pair("two names"), link := pair.programs "\link", program := RealPath(A_AhkPath), other := T_File(pair.programs "\other.exe", "another copy"), made := ""
    T_Junction(link, RegExReplace(program, "\\[^\\]+$"))
    opened := link RegExReplace(program, "^.*(?=\\)")
    register(name, wanted, rest*) {
        made .= TaskSays(wanted)
    }
    try {
        T_Play(pair, "normal"), whose.guarded := true
        WinSetTitle(opened, "ahk_id " A_ScriptHwnd)
        lowered := TaskSays(LoginTask(T_Sid(), opened, false))
        for row in [["the link", opened, 1, lowered], ["the real path", program, 1, lowered], ["another copy that is there", other, 0, ""], ["nothing", "", 0, lowered]] {
            task := { account: T_Sid(), program: row[2], elevated: true, says: TaskSays(LoginTask(T_Sid(), row[2], true)) }, made := ""
            Eq(LoginTaskIsElevated(MyPath(), () => task) ? 1 : 0, row[3], "this program with highest rights, for a task that names " row[1])
            Eq(SetLoginTask(, "off", () => task, , register) "|" made, "0|" row[4], "what is made of a task that names " row[1])
        }
        whose.copyOf := T_Sid()
        Eq(IsProgram(program, MyPath()), 0, "a protected copy has one name")
    } finally {
        try DirDelete(link)
    }
}
Test_ElevatedCopyFollowsNoLinkToItsPartner() {
    ; guarded stands for the administrator rights that this process does not have. With normal rights the answer is as before.
    if (!T_NormalRights())
        return
    pair := T_Pair("partner"), link := pair.programs "\link", second := pair.programs "\second", program := RealPath(A_AhkPath), T_Play(pair, "normal")
    T_Junction(link, pair.programs "\normal"), T_Junction(second, RegExReplace(program, "\\[^\\]+$"))
    opened := second RegExReplace(program, "^.*(?=\\)")
    try {
        for row in [["the same path", pair.normal, pair.normal, "1 1"], ["a link that leads here", pair.normal, link "\minimize-to-tray.exe", "1 0"]
            , ["the real path, this one opened through a link", opened, program, "1 1"], ["another program", pair.normal, A_WinDir "\explorer.exe", "0 0"], ["nothing", pair.normal, "", "0 0"]] {
            WinSetTitle(row[2], "ahk_id " A_ScriptHwnd), T_File(pair.place "\source.txt", row[3]), got := ""
            for isGuarded in [false, true]
                whose.guarded := isGuarded, got .= (isGuarded ? " " : "") (IsPartner(pair.protected) ? 1 : 0)
            Eq(got, row[4], "partner with normal rights, and with more; source.txt names " row[1])
        }
    } finally {
        try DirDelete(link)
        try DirDelete(second)
    }
    ; An elevated copy with the setting off is not guarded, and neither is its uninstall. This process cannot be one, so look in the source.
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "((whose.guarded || A_IsAdmin) ? IsProgram(SourceOf(path), MyPath()) : "), "an elevated copy that is not guarded follows links")
}
; Rows for the login task. All tasks here have the suite's own name (see T_RunAll). What needs administrator rights is
; played: SetLoginTask() gets the task that is there, the account and the two actions from the row.
T_LoginAnswer(pair, words) {
    ; words: the setting (off, uninstalled, else on); other: this copy runs as somebody else; wants, click: who asked; the task there:
    ; none, or what it names (source, copy, moved, portable, share, usb, nothing), highest rights, exact (as the app makes
    ; it for the protected copy), stranger or unknown (its account); silent: Windows does not say.
    has := T_HasWord.Bind(words), program := "", made := "", other := "S-1-5-21-1-2-3-500"
    for word, path in Map("source", pair.normal, "copy", pair.protected, "moved", T_SANDBOX "\gone.exe", "portable", A_WinDir "\explorer.exe"
        , "share", "\\mtt-no-such-computer\share\minimize-to-tray.exe", "usb", T_FreeDrive() ":\minimize-to-tray.exe")
        program := has(word) ? path : program
    task := has("none") ? 0 : { account: has("stranger") ? other : has("unknown") ? "mtt-no-such-domain\mtt-nobody" : T_Sid(), program: program
        , elevated: has("highest"), says: TaskSays(LoginTask(T_Sid(), program, has("highest"), has("exact"))) }
    register(name, wanted, account, logonType, rights) {
        says := TaskSays(wanted) " " rights
        made := (says == TaskSays(LoginTask(T_Sid(), pair.protected, true, true)) " " LoginTaskRights(T_Sid(), true)) ? "protected"
            : (says == TaskSays(LoginTask(T_Sid(), pair.normal, false)) " " LoginTaskRights(T_Sid(), false)) ? "normal" : says
        if (name != SCHED_TASK_NAME || account != T_Sid() || logonType != 3 || wanted.Triggers.Item[1].UserId != T_Sid())
            made .= ", not for the person"
    }
    remove(name) {
        made := (name == SCHED_TASK_NAME) ? "deleted" : name " deleted"
        return 0
    }
    code := SetLoginTask(has("click") ? 2 : has("wants") ? 1 : 0, has("off") ? "off" : has("uninstalled") ? "gone" : "on"
        , () => has("silent") ? T_Fails(5) : task, () => has("other") ? other : T_Sid(), register, remove)
    return (made == "" ? "left alone" : made) (code ? ", error " code : "")
}
T_FreeDrive() {
    Loop Parse "ZYXWVUTSRQPONMLKJIHGFED" {
        if (DriveGetType(A_LoopField ":\") == "")
            return A_LoopField
    }
    Check(false, "test setup: every letter has a drive")
}
Test_LoginTaskTable() {
    ; Who meets which task and what becomes of it: section "The login task", for copies with administrator rights that others do not have.
    pair := T_Pair("login table"), program := FileRead(pair.normal, "RAW"), rows := Map("protected", [
        ; with the setting on, as the person
        ["none", "left alone"], ["none wants", "protected"], ["none click", "protected"],
        ["stranger source", "left alone"], ["stranger moved", "left alone"], ["stranger source wants", "left alone, error 183"], ["stranger source click", "protected"],
        ["unknown source", "left alone"],
        ["source", "protected"], ["source highest", "protected"], ["source source-gone", "protected"],
        ["copy highest exact", "left alone"], ["copy highest exact click", "protected"], ["copy exact", "protected"], ["copy highest", "protected"],
        ["moved", "protected"], ["nothing", "protected"],
        ["portable", "left alone"], ["portable highest", "left alone"], ["portable wants", "left alone"], ["portable click", "protected"],
        ["share", "left alone"], ["usb", "left alone"],
        ["silent", "left alone, error 5"], ["silent click", "left alone, error 5"],
        ; as somebody else
        ["other none", "left alone"], ["other none wants", "normal"], ["other source", "left alone"], ["other source highest", "normal"],
        ["other copy highest exact", "normal"], ["other moved", "normal"], ["other portable", "left alone"], ["other stranger source", "left alone"],
        ["other source source-gone", "left alone"], ["other copy highest exact no-source.txt", "left alone"],
        ; with the setting off
        ["off none", "left alone"], ["off source", "left alone"], ["off source highest", "normal"], ["off copy highest exact", "normal"], ["off moved", "normal"],
        ["off nothing", "normal"], ["off portable", "left alone"], ["off stranger copy highest exact", "left alone"], ["off other copy highest exact", "normal"],
        ["off silent", "left alone, error 5"],
        ["off copy highest exact source-gone", "deleted"], ["off source source-gone", "deleted"], ["off copy highest exact no-source.txt", "deleted"],
        ["off none source-gone", "left alone"], ["off portable source-gone", "left alone"], ["off stranger source source-gone", "left alone"],
        ; the app was uninstalled
        ["uninstalled source", "deleted"], ["uninstalled copy highest exact", "deleted"], ["uninstalled portable", "left alone"], ["uninstalled none", "left alone"],
        ["uninstalled stranger source", "left alone"],
    ], "normal", [
        ; the copy that makes the protected one
        ["none", "left alone"], ["source", "protected"], ["source highest", "protected"], ["copy highest exact", "left alone"], ["portable", "left alone"],
        ["stranger source", "left alone"], ["other source highest", "normal"], ["other source", "left alone"], ["source no-copy", "left alone"], ["silent", "left alone, error 5"],
        ["off source highest", "normal"], ["off copy highest exact", "normal"], ["off none", "left alone"],
    ])
    for side, list in rows {
        T_Play(pair, side), whose.guarded := true
        for row in list {
            has := T_HasWord.Bind(row[1])
            if (has("source-gone"))
                FileDelete(pair.normal)
            if (has("no-source.txt"))
                FileDelete(pair.place "\source.txt")
            if (has("no-copy"))
                FileDelete(pair.protected)
            Eq(T_LoginAnswer(pair, row[1]), row[2], side ", '" row[1] "'")
            T_File(pair.place "\source.txt", pair.normal)
            for path in [pair.normal, pair.protected] {
                if (!FileExist(path))
                    FileAppend(program, path, "RAW")
            }
        }
    }
}
Test_LoginTaskOfTheProtectedCopySaysExactlyThis() {
    ; It is not registered here: that needs the rights of an administrator (a probe of its own).
    program := "C:\Program Files\minimize-to-tray-protected\" T_Sid() "\minimize-to-tray.exe"
    task := LoginTask(T_Sid(), program, true, true), action := task.Actions.Item[1]
    Eq(task.Principal.LogonType " " task.Principal.RunLevel, "3 1", "only when logged on, highest rights")
    Eq(task.Triggers.Count " " task.Triggers.Item[1].Type " " task.Triggers.Item[1].UserId, "1 9 " T_Sid(), "triggers: how many, a logon, whose")
    Eq(task.Actions.Count "|" action.Path "|" action.Arguments, '1|' program '|"' program '"', "actions, program, argument")
    Eq(task.Settings.ExecutionTimeLimit " " task.Settings.MultipleInstances " " task.Settings.Priority, "PT0S 0 4", "time limit, a second start beside it, priority")
    Eq((task.Settings.DisallowStartIfOnBatteries ? 1 : 0) " " (task.Settings.StopIfGoingOnBatteries ? 1 : 0) " " (task.Settings.Enabled ? 1 : 0), "0 0 1", "kept from starting on battery, stopped then, enabled")
    Eq(T_AsWindowsSays(LoginTaskRights(T_Sid(), true)), T_AsWindowsSays("O:BAD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FRFX;;;" T_Sid() ")"), "owner and list with highest rights")
    Eq(T_AsWindowsSays(LoginTaskRights(T_Sid(), false)), T_AsWindowsSays("O:BAD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FA;;;" T_Sid() ")"), "owner and list with normal rights")
    Check(RegExMatch(action.Arguments, '"([^"]+)"\s*$', &m) && m[1] == program, "older versions do not read the protected copy in it")
}
T_LoginTaskBefore(program, elevated) {
    ; The lines of 1.0.38, for a comparison.
    svc := ComObject("Schedule.Service")
    svc.Connect()
    td := svc.NewTask(0)
    td.RegistrationInfo.Description := "Start minimize-to-tray at user logon"
    td.RegistrationInfo.Author := "bilbospocketses"
    td.Principal.LogonType := 3
    td.Principal.RunLevel := elevated ? 1 : 0
    trigger := td.Triggers.Create(9)
    trigger.UserId := UserSid()
    trigger.Enabled := true
    action := td.Actions.Create(0)
    action.Path := A_WinDir "\System32\cmd.exe"
    action.Arguments := '/c start "" "' . program . '"'
    s := td.Settings
    s.Enabled := true
    s.StartWhenAvailable := true
    s.DisallowStartIfOnBatteries := false
    s.StopIfGoingOnBatteries := false
    s.ExecutionTimeLimit := "PT30S"
    return td
}
Test_LoginTaskOfANormalCopyIsTheSameAsBefore() {
    ; First the whole text of the task, then a real one that a normal copy makes and reads.
    for elevated in [0, 1]
        Eq(LoginTask(UserSid(), "C:\a folder\a.exe", elevated).XmlText, T_LoginTaskBefore("C:\a folder\a.exe", elevated).XmlText, "the task, elevated " elevated)
    if (A_IsAdmin) {
        Check(false, "test setup: this row needs normal rights, an elevated copy may make a task with highest rights")
        return
    }
    try {
        Eq(CreateOrUpdateScheduledTask(1, , true), true, "answer of the making")
        task := TaskService().GetFolder("\").GetTask(SCHED_TASK_NAME).Definition, there := LoginTaskThere()
        Eq(task.Settings.ExecutionTimeLimit " " task.Settings.Priority " " task.Triggers.Count, "PT30S 7 1", "time limit, priority, triggers of the real one")
        Eq(there.says, TaskSays(T_LoginTaskBefore(A_ScriptFullPath, 0)), "what the real one says")
        Eq(there.program " " there.elevated, A_ScriptFullPath " 0", "program and highest rights as read")
        Eq(RegExMatch(there.account, "^S-1-") ? there.account : LookupSid(there.account), UserSid(), "account as read: " there.account)
    } finally {
        DeleteTask(SCHED_TASK_NAME)
    }
    Eq(LoginTaskThere(), 0, "the login task when there is none")
}
; Behind "minimize-to-tray-" the name of no task: Microsoft says of ITaskFolder that ".." cannot be used in a task's path. So Windows' answer
; is an error, and another one than "there is none".
T_NameWindowsRefuses() => "test\..\minimize-to-tray-test"
Test_LoginTaskThatWindowsDoesNotTellOfIsNotNone() {
    global SCHED_TASK_NAME
    T_Play(T_Pair("login silent"), "protected"), tried := 0, code := 0, own := SCHED_TASK_NAME
    try {
        Eq(LoginTaskThere(), 0, "no task of the suite's name")
        SCHED_TASK_NAME := "minimize-to-tray-" T_NameWindowsRefuses()
        Check(T_TriesTo(LoginTaskThere), "no error for a task that Windows does not tell of")
        said := T_DiagLog(() => code := SetLoginTask(1, "off", , , (*) => tried++, (*) => tried++))
        Check(code && code != 2 && tried == 0, "answer " code ", tasks made or deleted " tried)
        Check(InStr(said, "LOGIN ") && InStr(said, "error " code), "the log: " said)
        Eq(LoginTaskIsElevated(), false, "highest rights of a task that Windows does not tell of")
    } finally {
        SCHED_TASK_NAME := own
    }
}
Test_LoginTaskIsThePersonsByNameOrSid() {
    pair := T_Pair("login account"), T_Play(pair, "protected"), whose.sid := UserSid()
    for row in [[UserSid(), 1], [SessionAccount(), 1], [StrUpper(SessionAccount()), 1], ["S-1-5-18", 0], ["SYSTEM", 0], ["mtt-no-such-domain\mtt-nobody", 0], ["", 0]] {
        account := row[1], tried := 0
        SetLoginTask(0, "off", () => { account: account, program: T_SANDBOX "\gone.exe", elevated: false, says: "" }, , (*) => tried++)
        Eq(tried, row[2], "made anew, for a task of '" account "'")
    }
}
Test_LoginTaskIsMadeAgainWhenAnotherOneComesBetween() {
    pair := T_Pair("login tries"), T_Play(pair, "protected"), tried := 0, fails := 0
    register(*) {
        if (++tried <= fails)
            throw Error("(0x800700B7) there is one")
    }
    task := { account: T_Sid(), program: pair.normal, elevated: true, says: "" }
    for row in [[0, "0 1"], [2, "0 3"], [9, "183 5"]] {
        tried := 0, fails := row[1], code := 0
        said := T_DiagLog(() => code := SetLoginTask(0, "off", () => task, , register))
        Eq(code " " tried, row[2], "answer and tries when " fails " fail")
        Check(code ? InStr(said, "LOGIN ") && InStr(said, "error 183") : said == "", "log when " fails " fail: " said)
    }
}
T_TaskAfter() {
    ; What the suite's login task names now, and how many triggers it has: T_LoginTask() gives it none, the app one.
    if (!(there := LoginTaskThere()))
        return "none"
    return there.program ", " TaskService().GetFolder("\").GetTask(SCHED_TASK_NAME).Definition.Triggers.Count
}
Test_LoginTaskWhenTheSettingIsChangedInANormalCopy() {
    ; changed: the setting was changed just now; else a start. Where there is no task none is made, also when this copy still believes in one.
    global runOnLoginState
    gone := T_SANDBOX "\gone.exe", own := A_ScriptFullPath
    try {
        for row in [[true, "", "none"], [true, own, own ", 1"], [true, gone, own ", 1"], [true, A_AhkPath, A_AhkPath ", 0"]
            , [false, "", "none"], [false, own, own ", 0"], [false, gone, own ", 1"], [false, A_AhkPath, A_AhkPath ", 0"]] {
            DeleteTask(SCHED_TASK_NAME)
            if (row[2] != "")
                T_LoginTask(row[2])
            runOnLoginState := (row[1] || row[2] != "") ? 1 : 0
            FollowLoginTask(row[1], true)
            Eq(T_TaskAfter() ", " runOnLoginState, row[3] ", " (row[2] == "" ? 0 : 1), "task and what the menu shows, " (row[1] ? "changed" : "a start") ", with a task for '" row[2] "'")
        }
    } finally {
        DeleteTask(SCHED_TASK_NAME)
        runOnLoginState := 0, UpdateRunOnLoginUI()
    }
}
Test_FailedTurningOnShowsWhatWindowsHas() {
    global runOnLoginState
    T_Play(T_Pair("login shown"), "normal"), was := whose.Clone()
    try {
        for outcome in [0, 5] {
            reason := outcome, runOnLoginState := 1
            SetRunAsAdmin(1)
            T_Said(() => TurnOn(was, (*) => { done: false, error: reason }))
            Eq(runOnLoginState, 0, "Run on login in the menu after " (outcome ? "a failure" : "a No") ", with no task there")
        }
    } finally {
        runOnLoginState := 0, UpdateRunOnLoginUI()
    }
}
Test_NoteWhenRunOnLoginStaysOn() {
    ; A task with highest rights, which a normal copy cannot delete: the note says what to do, by whether the setting is on, and is no box. The
    ; task is a real one, that Windows refuses its deletion is played.
    global runAsAdminState, runOnLoginState
    if (A_IsAdmin) {
        Check(false, "test setup: this row needs normal rights, an elevated copy can delete the task")
        return
    }
    T_LoginTask(A_ScriptFullPath)
    try {
        for row in [[0, 1, "Windows did not allow the Run on login task to be changed. Start minimize-to-tray again, answer Yes to Windows' question, then change it."]
            , [1, 1, ""], [0, 0, "Windows did not allow the Run on login task to be changed. Turn on Run as Administrator, change it, then turn that off again."], [1, 0, ""]] {
            enabled := row[1], runAsAdminState := row[2], runOnLoginState := 1 - enabled, told := ""
            said := T_Said(() => told := T_Told(T_DiagLog(() => SetRunOnLogin(enabled, true, (*) => true, (*) => 0))))
            what := "switched " (enabled ? "on" : "off") ", setting " row[2]
            Eq(told, row[3], "the note, " what)
            Eq(said " " runOnLoginState, " 1", "a box, and what the menu shows, " what)
        }
    } finally {
        T_DeleteLoginTask()
        runOnLoginState := 0, UpdateRunOnLoginUI()
    }
}
Test_UninstallCountsThePersonsProtectedCopy() {
    pair := T_Pair("login uninstall"), T_Play(pair, "normal"), stranger := StrReplace(pair.protected, T_Sid(), "S-1-5-21-1-2-3-1002")
    DirCreate(RegExReplace(stranger, "\\[^\\]+$")), FileCopy(pair.protected, stranger)
    T_File(RegExReplace(stranger, "[^\\]+$", "source.txt"), pair.normal)
    try {
        for row in [[pair.protected, pair.normal, "0 1"], [pair.protected, A_AhkPath, "0 0"], [stranger, pair.normal, "0 0"], [A_AhkPath, pair.normal, "0 0"], [T_SANDBOX "\gone.exe", pair.normal, "1 1"]] {
            whose.sid := (A_Index == 5) ? UserSid() : T_Sid()       ; a program that is gone counts only in the person's own task, and these tasks have the real account
            T_File(pair.place "\source.txt", row[2]), T_LoginTask(row[1])
            Eq(LoginTaskNeedsUpdate(true) " " LoginTaskNeedsUpdate(true, true), row[3], "no other copy uses the settings, at a start and at the uninstall: task for " row[1] ", made from " row[2])
        }
        whose.sid := T_Sid(), FileDelete(pair.place "\source.txt"), T_LoginTask(pair.protected)
        Eq(LoginTaskNeedsUpdate(true, true), false, "the same without source.txt")
    } finally {
        DeleteTask(SCHED_TASK_NAME)
    }
}
; Rows for the uninstall. This process plays the program that the uninstaller starts once more, with settings below a key of the suite's
; own and a protected copy in the suite's folder; other copies are processes of their own (T_Copy). Windows' question and the start by the
; login task are played.
T_InTheHook(name, action) {
    pair := T_Pair(name), place := pair.programs "\minimize-to-tray-protected\" UserSid(), root := whose.root, given := A_Args.Length
    DirMove(pair.place, place, "R")
    pair.place := place, pair.protected := place "\minimize-to-tray.exe"
    T_Play(pair, "normal"), whose.sid := "", whose.root := whose.adminRoot := T_KEY()
    try {
        RegWrite("x", "REG_SZ", T_KEY() "\Software\something else", "x"), T_Setting(1)
        A_Args.Push("--veloapp-uninstall", "1.0.99")
        action(pair)
    } finally {
        A_Args.Length := given
        whose.root := root
        DeleteTask(SCHED_TASK_NAME)
        try RegDeleteKey(T_KEY())
    }
}
T_Uninstalls(answer := { done: true, error: 0 }, byTask := false, refusal := "", button := 0, deletes := false) {
    ; Returns what became of the settings, what Windows was asked for (P stands for the protected copy), what was said, and how often the
    ; deletion of a task that stayed was tried. refusal: Windows' number for that, else the task is really deleted. button: see T_Said().
    ; deletes: the program that Windows was asked for deletes the task.
    asked := "", tried := 0
    ask(line, how := "") {
        asked .= " asked for " (whose.sid == "" ? line : StrReplace(line, ProtectedProgram(), "P")) ", settings " SettingState(T_KEY()) ", " (DirExist(APP_DATA_DIR) ? "folder there" : "folder gone")
        if (deletes)
            DeleteTask(SCHED_TASK_NAME)
        return answer
    }
    start() {
        asked .= " by the task"
        return byTask
    }
    remove(name) {
        tried++
        return refusal == "" ? DeleteTask(name) : refusal
    }
    said := T_Said(() => Uninstall(ask, start, remove), button)
    return { state: SettingState(T_KEY()), asked: LTrim(asked), said: said, tried: tried }
}
T_Boxes(said) {
    ; Which messages of the uninstall T_Said() has seen, in their order: "task", "5", "task stays".
    said := StrReplace(said, "`r"), found := "", last := 0
    for which in ["task", 5, "task stays"] {
        if (at := InStr(said, AdminText(which)))
            found .= (at < last ? ", too early: " : ", ") which, last := at
    }
    return found == "" ? said : SubStr(found, 3)
}
Test_UninstallLetsTheProtectedCopyGo() {
    ; No copy runs. First everything that needs no answer, then the login task, then Windows' question.
    T_InTheHook("uninstall", Play)

    Play(pair) {
        question := 'by the task asked for "P", settings gone, folder gone', yes := { done: true, error: 0 }, no := { done: false, error: 0 }
        gone := T_SANDBOX "\gone.exe", key := StrReplace(SettingsKey("app"), "HKEY_CURRENT_USER\")
        for row in [
            ["none is there, a Yes",                    pair.normal, "",             1, yes, false, "gone", question,        false],
            ["none is there, a No",                     pair.normal, "",             1, no,  false, "gone", question,        true],
            ["it names the protected copy",             pair.normal, pair.protected, 1, no,  true,  "gone", "by the task",   false],
            ["it names this program, the setting off",  pair.normal, A_ScriptFullPath, 0, yes, false, "gone", question,      false],
            ["it names a third copy",                   pair.normal, A_AhkPath,      1, yes, false, "on",   "",              false],
            ["none, the copy is another program's",     A_AhkPath,   "",             1, yes, false, "on",   "",              false],
            ["the same with the setting off",           A_AhkPath,   "",             0, yes, false, "gone", "",              false],
            ["none, that other program is gone",        gone,        "",             1, yes, false, "gone", "",              false],
            ["none, no source.txt",                     "",          "",             1, yes, false, "gone", "",              false],
            ["none, the settings cannot be deleted",    pair.normal, "",             1, yes, false, "on",   "",              false],
        ] {
            what := "login task: " row[1]
            DirCreate(APP_DATA_DIR), T_ForgetRecords()
            T_Setting(row[4]), RegWrite("old", "REG_SZ", SettingsKey("run"), RUN_REG_VALUE)
            try FileDelete(pair.place "\source.txt")
            if (row[2] != "")
                T_File(pair.place "\source.txt", row[2])
            DeleteTask(SCHED_TASK_NAME)
            if (row[3] != "")
                T_LoginTask(row[3])
            isShut := InStr(row[1], "cannot be deleted")
            if (isShut)
                T_KeyRights(key, "D:(D;;SD;;;WD)(A;;KA;;;WD)")
            try
                result := T_Uninstalls(row[5], row[6])
            finally
                if (isShut)
                    T_KeyRights(key, "D:(A;;KA;;;WD)")
            Eq(result.state, row[7], "settings, " what)
            Eq(result.asked, row[8], "how it is started, " what)
            Check(row[9] ? InStr(result.said, AdminText(5, 0, pair.place)) : result.said == "", "message, " what ": " result.said)
            Eq(RegRead(SettingsKey("run"), RUN_REG_VALUE, "none"), "none", "the old entry for the login, " what)
            Check(FileExist(pair.protected), "the hook itself deleted the protected copy, " what)
        }
    }
}
Test_UninstallWithoutAProtectedCopyIsAsBefore() {
    T_InTheHook("uninstall as before", Play)
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(InStr(code, "        ReplaceRunningCopy(), ShowWindowsBeforeUninstall(), DeleteSettings(), AskAboutTask(ask, remove)`n        return`n"), "the order without a protected copy")

    Play(pair) {
        w := Victim("plain", 100, 100, "mtt before the uninstall")[1]
        Eq(PersonsCopyIsThere((*) => T_SANDBOX "\no such folder") " '" whose.sid "'", "0 ''", "no protected copy on this computer: there, and the person asked for")
        Eq(PersonsCopyIsThere() " " (whose.sid = UserSid()), "1 1", "this account's: there, and the person")
        FileDelete(pair.protected), whose.sid := ""
        HideAndStash(w)
        result := T_Uninstalls()
        Eq(result.state " '" result.asked "' '" result.said "'", "gone '' ''", "settings, question, message")
        Eq(Visible(w) " " (DirExist(APP_DATA_DIR) ? "there" : "gone"), "1 gone", "the hidden window and the person's folder")
        T_Setting(1), T_LoginTask(A_AhkPath)
        Eq(T_Uninstalls().state, "on", "settings that another copy uses")
        Eq(PersonOfHook().sid, UserSid(), "the person, for a hook that runs as the person")
        Eq(T_Found(PersonOfHook(() => "PC\Ann", () => "PC\Admin")), ", error 0", "the person, for a hook that runs as another account")
    }
}
Test_UninstallWaitsForTheProtectedCopyThatRuns() {
    ; One that runs leaves by itself once the settings are gone. Its source.txt goes with it, and nobody is asked.
    T_InTheHook("uninstall beside", Play)

    Play(pair) {
        runs := T_Copy(pair.protected, pair.protected), ranThen := -1
        SetTimer(ItLeaves, 50)
        result := T_Uninstalls()
        SetTimer(ItLeaves, 0)
        Eq(ranThen " " result.state " '" result.asked "' '" result.said "'", "1 gone '' ''", "it ran until it left by itself; settings, question, message")

        ; One that does not see it is asked to close. It ends without leaving, as one whose last look came too early.
        T_File(pair.place "\source.txt", pair.normal), T_Setting(1), silent := T_Copy(pair.protected, pair.protected)
        result := T_Uninstalls()
        Eq((ProcessExist(silent.pid) ? "runs" : "ended") " " result.asked, 'ended by the task asked for "P", settings gone, folder gone', "one that does not see it, and who is started then")
        T_EndCopy(silent)

        T_Setting(1), rest := T_Copy(pair.protected, pair.protected), looks := 0
        T_SetProp(rest.stub, "Rest.v1", 4711)
        SetTimer(IsAskedAtOnce, 50)
        T_Uninstalls()
        SetTimer(IsAskedAtOnce, 0)
        Eq(ProcessExist(rest.pid) ? "runs" : "ended", "ended", "the rest of a protected copy")
        T_EndCopy(rest)

        T_Setting(1), T_LoginTask(A_AhkPath), closes := T_Copy(pair.protected, pair.protected)
        result := T_Uninstalls()
        Eq((ProcessExist(closes.pid) ? "runs" : "ended") " " result.state " '" result.asked "'", "ended on ''", "settings that another copy uses: the protected copy, settings, question")
        T_EndCopy(closes)

        DeleteTask(SCHED_TASK_NAME), stays := T_Copy(pair.protected, pair.protected), T_SetProp(stays.stub, "Ending", 1)
        result := T_Uninstalls()
        Eq((ProcessExist(stays.pid) ? "runs" : "ended") " " result.state " '" result.asked "' '" result.said "'", "runs gone '' ''", "one that is ending gets no second request, and no question comes while it runs")

        ItLeaves() {
            if (SettingState(T_KEY()) != "gone")
                return
            SetTimer(ItLeaves, 0)
            Sleep(1000)                     ; as long as it takes to see it
            ranThen := ProcessExist(runs.pid) ? 1 : 0
            T_SetProp(runs.stub, "Ending", 1)
            FileDelete(pair.place "\source.txt")
            T_EndCopy(runs)
        }
        IsAskedAtOnce() {
            ; Is it still there ten turns after the settings are gone, the uninstall stands still here: it ends only when it was asked before.
            if (SettingState(T_KEY()) != "gone" || ++looks <= 10)
                return
            SetTimer(IsAskedAtOnce, 0)
            T_Wait(() => !ProcessExist(rest.pid), "the rest of a protected copy was not asked at once")
        }
    }
}
Test_UninstallShowsWindowsThatOnlyTheirMarkTellsOf() {
    ; Of a protected copy that crashed. One that runs and belongs to another program keeps its windows.
    T_InTheHook("uninstall marks", Play)

    Play(pair) {
        w := Victim("plain", 100, 100, "mtt of a crashed copy", "mtt of a copy that runs")
        for hwnd in w
            WinHide(hwnd), T_SetProp(hwnd, "Holder", 4711 + A_Index), T_SetProp(hwnd, "Hidden", 20260102030405)
        T_File(pair.place "\source.txt", A_AhkPath)
        other := T_Copy(pair.protected, pair.protected)
        T_SetProp(other.stub, "HandOver.v1", 4713)
        result := T_Uninstalls()
        Eq(Visible(w[1]) " " T_Marks(w[1]), "1 none", "the window of the one that crashed")
        Eq(Visible(w[2]) " " T_Marks(w[2]) " " (ProcessExist(other.pid) ? "runs" : "ended") " " result.state, "0 mark and holder runs on", "the window of the other one, that copy, the settings")
    }
}
Test_MessageOfTheUninstallClosesByItself() {
    ; In a running copy a message stays until the person closes it. That one is opened first here, so it would be the first to go.
    given := A_Args.Length, first := 0, stillThere := -1, gaveUp := false
    box() => WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())
    SetTimer(InTheUninstall, -500)
    ShowAdminText(6, 0, "the first message")
    Eq(stillThere, 1, "the message of a running copy when that of the uninstall has gone")

    InTheUninstall() {
        if (!(first := box()))
            return SetTimer(InTheUninstall, -100)
        A_Args.Push("--veloapp-uninstall")
        SetTimer(GiveUp, -120000)
        try
            ShowAdminText(5, 0, "the second message")
        finally
            SetTimer(GiveUp, 0), A_Args.Length := given
        Check(!gaveUp, "the message of the uninstall was still there after two minutes")
        stillThere := Visible(first)            ; one whose time is over is only hidden until its own turn comes
        try PostMessage(0x0010, 0, 0, , "ahk_id " first)        ; WM_CLOSE
    }
    GiveUp() {
        gaveUp := true
        for window in WinGetList("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist()) {
            if (window != first)
                PostMessage(0x0010, 0, 0, , "ahk_id " window)
        }
    }
}
; Rows for the login task that Windows does not let an uninstall delete. Its refusal, Windows' question and schtasks.exe are played; the tasks
; are real ones with normal rights. A box is answered at once, and the time after which it closes is only read.
Test_UninstallAsksAboutTheTaskThatStays() {
    T_InTheHook("uninstall task", Play)

    Play(pair) {
        DirDelete(pair.programs "\minimize-to-tray-protected", true)         ; whose.sid stays empty, as on most computers
        line := 'asked for "' SystemFolder() '\schtasks.exe" /Delete /TN ' SCHED_TASK_NAME " /F, settings gone, folder gone"
        for row in [
            ["a Yes, and it is gone",                A_ScriptFullPath,        6, true,  true,  line, "task"],
            ["a Yes, a failure, and it is gone",     A_ScriptFullPath,        6, false, true,  line, "task"],
            ["a Yes, then a No to Windows",          A_ScriptFullPath,        6, false, false, line, "task, task stays"],
            ["a Yes, and it is still there",         A_ScriptFullPath,        6, true,  false, line, "task, task stays"],
            ["a No",                                 A_ScriptFullPath,        7, true,  false, "",   "task, task stays"],
            ["it starts a program that is gone",     T_SANDBOX "\gone.exe",   7, true,  false, "",   "task, task stays"],
        ] {
            DirCreate(APP_DATA_DIR), T_ForgetRecords(), T_Setting(1), T_LoginTask(row[2])
            result := T_Uninstalls({ done: row[4], error: 0 }, false, 5, row[3], row[5])
            Eq(result.asked, row[6], "what Windows was asked for, " row[1])
            Eq(T_Boxes(result.said), row[7], "what was said, " row[1])
            Eq(result.state " " result.tried, "gone 1", "settings, and how often the deletion was tried again, " row[1])
        }
    }
}
Test_UninstallAsksNothingWithoutNeed() {
    says := 0, refusal := 5, tried := 0, shown := ""
    for row in [
        ["no task",                                         0,                              5,    0],
        ["it starts another copy, which is there",          { program: A_AhkPath },         5,    0],
        ["it does not say what it starts",                  { program: "" },                5,    0],
        ["Windows does not say whether there is one",       "error",                        5,    0],
        ["it can be deleted",                               { program: A_ScriptFullPath },  0,    1],
        ["the deletion fails for another reason",           { program: A_ScriptFullPath },  1359, 1],
        ["the program is gone, but it is another account's task", { program: T_SANDBOX "\gone.exe", account: "S-1-5-21-1-2-3-1002" }, 5, 0],
        ["the program is on a drive that is away",          { program: T_FreeDrive() ":\minimize-to-tray.exe", account: UserSid() }, 5, 0],
    ] {
        says := row[2], refusal := row[3], tried := 0, shown := ""
        said := T_Said(() => AskAboutTask(ask, remove, true, there, box))
        Eq(shown said, "", "a box or a question, " row[1])
        Eq(tried, row[4], "how often the deletion was tried, " row[1])
    }

    there() {
        if (says is String)
            throw OSError(1722)     ; RPC_S_SERVER_UNAVAILABLE
        return says
    }
    remove(name) {
        tried++
        return refusal
    }
    box(text, title, options) {
        shown .= "box "
        return "Yes"
    }
    ask(line, how := "") {
        shown .= "question "
        return { done: false, error: 0 }
    }
}
Test_TaskIsAskedAboutOnce() {
    ; With a protected copy of the person: that one deletes the task itself when it goes.
    T_InTheHook("uninstall task once", Play)

    Play(pair) {
        key := StrReplace(SettingsKey("app"), "HKEY_CURRENT_USER\"), question := 'by the task asked for "P", settings gone, folder gone'
        for row in [        ; what the protected copy was made from, the task, the setting, whether that task starts it, a Yes to Windows, the refusal, asked, said, tried
            ["a Yes for the protected copy",                         pair.normal, A_ScriptFullPath, 1, false, true,  5, question,      "",                 0],
            ["the login task starts it",                             pair.normal, pair.protected,   1, true,  false, 5, "by the task", "",                 0],
            ["a No for the protected copy",                          pair.normal, A_ScriptFullPath, 1, false, false, 5, question,      "5, task stays",    1],
            ["a No, and the task can be deleted",                    pair.normal, A_ScriptFullPath, 1, false, false, 0, question,      "5",                1],
            ["a No, and the task starts the protected copy",         pair.normal, pair.protected,   1, false, false, 5, question,      "5",                0],
            ["the settings cannot be deleted",                       pair.normal, A_ScriptFullPath, 1, false, false, 5, "",            "task, task stays", 1],
            ["another program uses the settings",                    A_AhkPath,   A_ScriptFullPath, 1, false, false, 5, "",            "",                 0],
            ["another program's protected copy, the setting off",    A_AhkPath,   A_ScriptFullPath, 0, false, false, 5, "",            "task, task stays", 1],
        ] {
            DirCreate(APP_DATA_DIR), T_ForgetRecords(), T_Setting(row[4])
            T_File(pair.place "\source.txt", row[2]), T_LoginTask(row[3])
            isShut := InStr(row[1], "cannot be deleted")
            if (isShut)
                T_KeyRights(key, "D:(D;;SD;;;WD)(A;;KA;;;WD)")
            try
                result := T_Uninstalls({ done: row[6], error: 0 }, row[5], row[7], 7)
            finally
                if (isShut)
                    T_KeyRights(key, "D:(A;;KA;;;WD)")
            Eq(result.asked, row[8], "what Windows was asked for, " row[1])
            Eq(T_Boxes(result.said), row[9], "what was said, " row[1])
            Eq(result.tried, row[10], "how often the deletion was tried, " row[1])
        }
        running := T_Copy(pair.protected, pair.protected)
        Eq(answerOf(), "goes", "answer for a protected copy that runs")
        T_EndCopy(running), FileDelete(pair.protected)
        Eq(answerOf(), "", "answer without a protected copy")

        answerOf() {
            answer := "none"
            T_Said(() => answer := LetProtectedCopyGo((*) => { done: false, error: 0 }, (*) => false))
            return answer
        }
    }
}
Test_BoxAboutTheTaskClosesByItself() {
    shown := asked := "", reply := "Timeout", given := A_Args.Length, onTop := ""
    said := T_Said(() => AskAboutTask(ask, (*) => 5, true, there, box))
    Eq(shown, "YesNo Icon! T20 0x40000, minimize-to-tray, 1", "options, title and text of the question")
    Eq(asked "'" said "'", "''", "asked and said after its time is over")
    reply := "Yes", T_Said(() => AskAboutTask(ask, (*) => 5, true, there, box))
    Eq(asked, '"' SystemFolder() '\schtasks.exe" /Delete /TN ' SCHED_TASK_NAME " /F, and it waits for the end", "what Windows is asked for after a Yes")
    SetTimer(Look, 50)
    try {
        ShowAdminText("task stays", 0)
        A_Args.Push("--veloapp-uninstall")
        ShowAdminText("task stays", 0)
    } finally
        SetTimer(Look, 0), A_Args.Length := given
    Eq(onTop, "01", "a message is always on top, first in a running copy, then in the uninstall")

    box(text, title, options) {
        shown := options ", " title ", " (text == AdminText("task"))
        return reply
    }
    ask(line, how := "") {
        asked .= line (how == RunWait ? ", and it waits for the end" : "")
        return { done: false, error: 0 }
    }
    there() {
        return { program: A_ScriptFullPath }
    }
    Look() {
        static last := 0
        window := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())
        if (window && window != last)
            last := window, onTop .= (WinGetExStyle(window) & 8) ? 1 : 0       ; WS_EX_TOPMOST
        if (window)
            PostMessage(0x0010, 0, 0, , window)         ; WM_CLOSE
    }
}
Test_TaskThatIsAnotherCopysAfterAYesIsNotDeleted() {
    Eq(T_TaskChangesMeanwhile("Yes"), "asked for '', said '', " A_AhkPath ", 0", "what Windows was asked for, what was said, and the task then")
}
Test_TaskThatIsAnotherCopysAfterANoIsNotMentioned() {
    Eq(T_TaskChangesMeanwhile("No"), "asked for '', said '', " A_AhkPath ", 0", "what Windows was asked for, what was said, and the task then")
}
T_TaskChangesMeanwhile(answer) {
    ; While the question stands, another copy, which is there, puts its own login task in the place of this one's.
    asked := ""
    T_LoginTask(A_ScriptFullPath)
    try {
        said := T_Said(() => AskAboutTask(ask, (*) => 5, true, , box))
        return "asked for '" asked "', said '" T_Boxes(said) "', " T_TaskAfter()
    } finally
        DeleteTask(SCHED_TASK_NAME)

    box(*) {
        T_LoginTask(A_AhkPath)
        return answer
    }
    ask(line, how := "") {
        asked .= "the deletion", DeleteTask(SCHED_TASK_NAME)
        return { done: true, error: 0 }
    }
}
Test_TextsAboutTheTask() {
    Eq(AdminText("task"), "The login task of minimize-to-tray can only be removed by an administrator. If it stays, Windows shows an error at each sign-in, because the app is gone.`n`nRemove the task now? Windows will ask for your permission.", "the question")
    Eq(AdminText("task stays"), "The login task is still there. To remove it later, open Windows Terminal or PowerShell as administrator and run:`n`nschtasks /Delete /TN minimize-to-tray /F", "the message")
}
Test_UninstallTakesThePicturesAway() {
    ; The two pictures that the compiled app writes into the folder for temporary files, and the task of an old version.
    names := ["TEMP", "TMP"], was := Map(), relaunch := "minimize-to-tray-relaunch", folder := T_SANDBOX "\pictures"
    for name in names
        was[name] := EnvGet(name)
    try
        T_InTheHook("uninstall pictures", Play)
    finally {
        for name in names
            EnvSet(name, was[name])
        DeleteTask(relaunch)
    }

    Play(pair) {
        FileDelete(pair.protected), DirCreate(folder)
        EnvSet("TEMP", folder), EnvSet("TMP", folder)
        Eq(A_Temp, folder, "test setup: the folder for temporary files")
        for row in [["the last copy", "", false, "gone gone", "gone"], ["another copy uses the settings", A_AhkPath, false, "there there", "there"]
            , ["with administrator rights, the setting on", "", true, "there there", "gone"]] {
            T_Setting(1), DeleteTask(SCHED_TASK_NAME), T_LoginTask(A_AhkPath, relaunch)
            if (row[2] != "")
                T_LoginTask(row[2])
            image := T_File(folder "\minimize-to-tray-app.png", "x"), icon := T_File(folder "\minimize-to-tray-app-update.ico", "x")
            whose.guarded := row[3]
            DeleteSettings()
            whose.guarded := false
            Eq((FileExist(image) ? "there" : "gone") " " (FileExist(icon) ? "there" : "gone"), row[4], "the picture and the icon, " row[1])
            Eq(TaskIsThere(relaunch) ? "there" : "gone", row[5], "the old relaunch task, " row[1])
        }
    }
}
Test_ProtectedCopyDoesNothingForTheInstaller() {
    ; Nobody of ours starts it so. Windows is asked nothing, no folder and no setting is looked at.
    for words, wanted in Map("elevated copy-S-person on hook", "0", "elevated copy-S-person hook", "0", "copy-S-person hook", "0", "elevated copy-S-third hook", "0", "elevated copy-S-person unknown elevating hook", "0", "elevated copy-S-person", "goes on") {
        answer := T_Decide(words, &asked)
        Eq(answer.exit == "" ? "goes on" : String(answer.exit), wanted, "for '" words "'")
        if (wanted == "0")
            Eq(asked "|" answer.say "|" answer.guarded, "|0|0", "asked, message and rights for '" words "'")
    }
}
Test_HookGoesOnOnlyWithWindowsOwnEnvironment() {
    ; Who owns new files does not matter to it: it makes none. Without administrator rights Windows refuses that step.
    pair := T_Pair("first lines of a hook"), names := ["SystemRoot", "windir", "ComSpec", "PATH", "TEMP", "TMP"], was := Map(), folder := A_WorkingDir, given := A_Args.Length
    if (!T_NormalRights())
        return
    for name in names
        was[name] := EnvGet(name)
    try {
        T_Play(pair, "normal"), whose.guarded := true
        for name in names
            EnvSet(name, T_SANDBOX "\from the person")
        Check(FirstLines(), "test setup: Windows gives new files to Administrators")
        A_Args.Push("--veloapp-uninstall")
        Eq(FirstLines(), 0, "answer for a hook")
        Eq(EnvGet("SystemRoot") "|" EnvGet("windir") "|" EnvGet("ComSpec"), A_WinDir "|" A_WinDir "|" SystemFolder() "\cmd.exe", "environment of a hook")
    } finally {
        A_Args.Length := given
        for name in names
            EnvSet(name, was[name])
        SetWorkingDir(folder)
    }
    ; When that fails, too, nothing more is started or loaded. The start cannot be run here, so look in the source.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(InStr(code, '        if (HasArg("--veloapp-uninstall"))`n            ShowWindowsBeforeUninstall()`n        ExitApp(0x20000000 + code)`n'), "a hook goes on with the person's environment")
    Check(InStr(code, "person: (*) => StartedByVelopack() ? PersonOfHook() : FindPerson(), "), "a hook that runs as another account looks after the person's settings")
}
Test_ReadmeNamesWhatTheAppUses() {
    text := FileRead(A_ScriptDir "\..\README.md", "UTF-8")
    for what in ["C:\Program Files" RegExReplace(ProtectedFolder("S-1-5", (*) => ""), "\\[^\\]+$"), "**" StrReplace(ADMIN_MENU_LABEL, "&") "**", "**" StrReplace(RUN_MENU_LABEL, "&") "**", "%LocalAppData%" SubStr(APP_DATA_DIR, StrLen(EnvGet("LOCALAPPDATA")) + 1)]
        Check(InStr(text, what, true), "the README does not have " what)
}
; Rows for the grades of units 6 to 8.
T_LeftHidden(hwnd) {
    ; A copy with the setting on has hidden this window and is gone.
    WinHide(hwnd)
    T_SetProp(hwnd, "Holder", 4712), T_SetProp(hwnd, "Hidden", 20260102030405)
}
Test_LastStartAfterTheUninstallShowsTheWindows() {
    ; All programs here have normal rights. That this start can also show the windows of elevated ones is for a guest.
    pair := T_AsProtected("last start"), w := Victim("plain", 100, 100, "mtt left hidden", "mtt of a copy that runs")
    other := T_Copy(pair.programs "\portable\minimize-to-tray.exe", A_AhkPath)
    try {
        RegWrite("x", "REG_SZ", T_KEY() "\Software\something else", "x")
        Eq(SettingState(T_KEY()), "gone", "test setup: the settings after the uninstall")
        T_LeftHidden(w[1]), T_HasHidden(other, w[2])
        Eq(T_Said(() => LeaveAtOnce(false)), "", "message")
        Eq(Visible(w[1]) " " T_Marks(w[1]), "1 none", "the window of a copy that is gone")
        Eq(Visible(w[2]) " " T_Marks(w[2]), "0 mark and holder", "the window of a copy that runs")
    } finally {
        try RegDeleteKey(T_KEY())
    }
}
Test_StartWithTheSettingOffLeavesTheWindowsHidden() {
    ; The program it was made from offers them. That one runs already here, so nothing is started.
    pair := T_AsProtected("starts with it off"), w := Victim("plain", 100, 100, "mtt left hidden for the source")[1]
    T_Copy(pair.normal, pair.normal)
    try {
        T_Setting(0), T_LeftHidden(w)
        Eq(T_Said(() => LeaveAtOnce(true)), "", "message")
        Eq(Visible(w) " " T_Marks(w), "0 mark and holder", "the window of a copy that is gone")
    } finally {
        try RegDeleteKey(T_KEY())
    }
}
Test_ProtectedCopyOfAnUnknownProgramIsAnothers() {
    ; The uninstall of another program: in doubt the settings stay.
    T_InTheHook("uninstall unknown", Play)

    Play(pair) {
        note := pair.place "\source.txt", away := T_FreeDrive() ":\minimize-to-tray\minimize-to-tray.exe"
        Eq(PersonsCopyIsThere(), 1, "test setup: the person's protected copy")
        for row in [["this program", pair.normal, "1 0"], ["another program", A_AhkPath, "1 1"], ["a program that is gone", T_SANDBOX "\gone.exe", "1 0"]
            , ["a program on a drive that is missing", away, "1 1"], ["a program in a share that is missing", "\\localhost\mtt-no-such-share\minimize-to-tray.exe", "1 1"]]
            T_File(note, row[2]), Eq(answers(), row[3], "source.txt names " row[1])
        FileDelete(note)
        Eq(answers(), "1 0", "no source.txt")

        for what in ["source.txt that nobody can read now", "a drive that is missing"] {
            DirCreate(APP_DATA_DIR), T_File(note, A_Index == 1 ? pair.normal : away), T_Setting(1)
            held := (A_Index == 1) ? FileOpen(note, "r -rwd") : 0
            try {
                Eq(answers(), "1 1", what)
                result := T_Uninstalls()
            } finally {
                if (held)
                    held.Close()
            }
            Eq(result.state " '" result.asked "' '" result.said "'", "on '' ''", "settings, question and message of the whole uninstall, " what)
        }

        answers() {
            ; First whether nothing is another's with the setting off, then the answer with the setting on.
            T_Setting(0), isOff := ProtectedCopyIsAnothers() ? 0 : 1
            T_Setting(1)
            return isOff " " (ProtectedCopyIsAnothers() ? 1 : 0)
        }
    }
}
T_PlayedTasks(program) {
    ; Stands for Windows' list with the login task in it. refuse: so many new tasks are refused after the old one was deleted; between: what
    ; another program has made by then; keeps: Windows does not even delete the old one. pause: the shortest time between two tries.
    list := { task: { account: T_Sid(), program: program, elevated: true, says: "" }, refuse: 0, between: 0, keeps: false, tries: 0, last: 0, pause: 0 }
    list.there := (*) => list.task, list.register := register
    return list

    register(name, wanted, rest*) {
        list.tries += 1, list.pause := Min(list.pause, A_TickCount - list.last), list.last := A_TickCount
        if (list.keeps)
            T_Fails(5)
        list.task := 0
        if (list.refuse > 0) {
            list.refuse -= 1, list.task := list.between
            T_Fails(5)
        }
        list.task := { account: T_Sid(), program: program, elevated: false, says: TaskSays(wanted) }
    }
}
T_AskFor(list, asked := 0) {
    ; One call with the setting off: its answer, the tries, whether a task is there then, and whether one counts as lost.
    list.tries := 0, list.pause := 1000000, list.last := 0, there := list.there, register := list.register
    code := SetLoginTask(asked, "off", there, , register, (*) => T_Fails(1359))
    return code " " list.tries " " (list.task ? "there" : "none") " " (whose.loginLost ? "lost" : "not lost")
}
Test_LoginTaskSurvivesASourceThatCannotBeRead() {
    ; The setting goes off in a moment in which source.txt cannot be read. This copy has read it at its start.
    pair := T_AsProtected("login source"), made := "", task := { account: T_Sid(), program: pair.protected, elevated: true, says: "" }
    register(name, wanted, rest*) {
        made .= "made " TaskSays(wanted)
    }
    remove(name) {
        made .= "deleted"
        return 0
    }
    held := FileOpen(pair.place "\source.txt", "r -rwd")
    try {
        Eq(SetLoginTask(, "off", () => task, , register, remove) " " made, "0 made " TaskSays(LoginTask(T_Sid(), pair.normal, false)), "answer, and what becomes of the task")
    } finally {
        held.Close()
    }
}
Test_LoginTaskThatIsLostIsMadeAgain() {
    ; The old one is deleted and every new one refused: this copy remembers that. A task that the person has switched off never comes back.
    pair := T_AsProtected("login lost"), list := T_PlayedTasks(pair.normal)
    T_Setting(0)
    list.refuse := 5
    Eq(T_AskFor(list), "5 5 none lost", "five refusals")
    Check(list.pause >= 40, "the shortest pause between two tries: " list.pause " ms")
    list.refuse := 5
    Eq(T_AskFor(list), "5 5 none lost", "five more at the next call")
    Eq(T_AskFor(list), "0 1 there not lost", "a call after that, with none refused")
    list.task := 0
    Eq(T_AskFor(list), "0 0 none not lost", "after the person has switched it off")

    list := T_PlayedTasks(pair.normal), list.refuse := 5, T_AskFor(list)
    list.task := { account: T_Sid(), program: pair.normal, elevated: false, says: "" }
    Eq(T_AskFor(list), "0 1 there not lost", "lost, then another copy has made one")
    list.task := 0
    Eq(T_AskFor(list), "0 0 none not lost", "and the person has switched that one off")

    list := T_PlayedTasks(pair.normal), list.refuse := 5
    Eq(T_AskFor(list), "5 5 none lost", "lost once more")
    DeleteScheduledTask()
    Eq(T_AskFor(list), "0 0 none not lost", "and the person switches it off in this copy")

    list := T_PlayedTasks(pair.normal), list.keeps := true
    Eq(T_AskFor(list), "5 5 there not lost", "the old one cannot even be deleted")
    list := T_PlayedTasks(pair.normal), list.task := 0, list.refuse := 5
    Eq(T_AskFor(list, 1), "5 5 none not lost", "there was none, and the wanted one is refused")
}
Test_RetryLeavesTheTaskOfAnotherPerson() {
    ; There is one login task for the whole computer. The other person's comes just after the old one was deleted.
    pair := T_AsProtected("login other person"), others := { account: "S-1-5-21-1-2-3-500", program: pair.normal, elevated: false, says: "" }
    for asked in [0, 2] {
        list := T_PlayedTasks(pair.normal), list.refuse := 5, list.between := others
        Eq(T_AskFor(list, asked) " " (list.task == others), "5 1 there not lost 1", "another person's, " (asked ? "after a click" : "by itself"))
    }
    list := T_PlayedTasks(pair.normal), list.refuse := 1, list.between := { account: T_Sid(), program: pair.normal, elevated: false, says: "" }
    Eq(T_AskFor(list), "0 2 there not lost", "one of the same person")
}
Test_RestCopyTellsOnceThatTheLoginTaskIsLost() {
    ; This process may delete the task but has no right to make the new one. The task that removes the protected copy is there, for a person
    ; that does not exist, so only the login task is open.
    global SCHED_TASK_NAME
    if (!T_NormalRights())
        return
    pair := T_Pair("rest login"), own := SCHED_TASK_NAME, removal := RemovalTaskName(T_Sid()), said := "", text := AdminText("login lost")
    look() {
        restCopy.notBefore := 0
        LookAtSetting()
        Sleep(300)              ; the message comes in a thread of its own, and T_Said() closes it
    }
    try {
        SCHED_TASK_NAME := removal, T_LoginTask(A_AhkPath), SCHED_TASK_NAME := own
        T_BecomeRest(pair, "mtt of the rest"), whose.sid := UserSid()
        T_LoginTask(T_SANDBOX "\gone.exe"), T_Setting(0)
        for wanted in [1, 0, 0] {
            logText := T_DiagLog(() => said := T_Said(look))
            StrReplace(said, text, , , &times)
            Eq(times " " T_TaskAfter() " " (InStr(logText, "LOGIN the login task") ? "a try" : "no try"), wanted " none a try", "messages, the task and the log at look " A_Index)
            Check(SubStr(restCopy.seen, 1, 1) != "0" && restCopy.notBefore > A_TickCount, "no other try after a while, look " A_Index)
        }
        Eq(T_Exits, 0, "ends of the rest copy")
    } finally {
        SCHED_TASK_NAME := own
        DeleteTask(own), DeleteTask(removal)
        try RegDeleteKey(whose.adminRoot)
    }
}
Test_SettingThatCannotBeReadIsNotOn() {
    ; This copy was turned off and still waits for the program it was made from. Only a setting that was read as on turns it on again, and
    ; then the login task follows.
    global runAsAdminState
    pair := T_AsProtected("unreadable setting"), key := StrReplace(SettingsKey("app", T_KEY()), "HKEY_CURRENT_USER\"), followed := "", isShut := false
    follow(changed) {
        followed .= changed ? "follows" : "looks"
    }
    try {
        T_Setting(0), runAsAdminState := 0
        T_KeyRights(key, "D:(D;;KR;;;WD)(A;;KA;;;WD)"), isShut := true
        Eq(SettingState(T_KEY()), "on", "test setup: a setting that nobody may read")
        LookAtOwnSetting(follow)
        Eq(IsRunAsAdminEnabled() " '" followed "'", "0 ''", "the menu and the login task, a setting that nobody may read")
        T_KeyRights(key, "D:(A;;KA;;;WD)"), isShut := false
        LookAtOwnSetting(follow)
        Eq(IsRunAsAdminEnabled() " '" followed "'", "0 ''", "the same, read as off")
        T_Setting(1), LookAtOwnSetting(follow), LookAtOwnSetting(follow)
        Eq(IsRunAsAdminEnabled() " '" followed "'", "1 'follows'", "the same after two looks, read as on")
    } finally {
        if (isShut)
            T_KeyRights(key, "D:(A;;KA;;;WD)")
        try RegDeleteKey(T_KEY())
    }
}
; Rows for the grades of units 1, 2 and 4.
T_StandIn(number) {
    ; A window with the title and the property of another running copy's stub window stands in for that copy.
    other := Gui(, "minimize-to-tray-stub")
    T_SetProp(other.Hwnd, "HandOver.v1", number)
    return other
}
T_LeaveHidden() {
    global cleanupRestoreOnExit := false
    try T_Exit()
    finally {
        cleanupRestoreOnExit := true
    }
}
Test_WindowInTwoTraysStaysWithItsMark() {
    ; This copy has the setting off and a window in its tray. Another copy, from another folder and with the setting on, has taken it, too.
    ; Whatever this one does then, the window keeps that copy's mark, and somebody offers it in the end.
    if (!T_NormalRights())
        return
    w := Victim("plain", 100, 100, "mtt in two trays", "mtt in this tray alone", "mtt marked here and then there")
    HideAndStash(w[1]), HideAndStash(w[2]), HideAndStash(w[3])
    other := T_StandIn(4711)
    try {
        T_OtherCopyTakes(w[1], true)
        SetRunAsAdmin(1)
        Eq(T_Prop(w[1], "Holder") " " T_Prop(w[1], "Hidden"), "4711 20260102030405", "number and time when the setting is turned on here")
        Eq(T_Prop(w[2], "Holder") " " T_Prop(w[3], "Holder"), OwnNumber() " " OwnNumber(), "numbers on this copy's own windows then")
        T_SetProp(w[3], "Holder", 4711), T_SetProp(w[3], "Hidden", 20260102030405)      ; that copy has brought it back and hidden it again
        SetRunAsAdmin(0)
        Eq(T_Prop(w[1], "Holder") " " T_Prop(w[1], "Hidden"), "4711 20260102030405", "number and time after a No")
        Eq(T_Prop(w[3], "Holder") " " T_Prop(w[3], "Hidden"), "4711 20260102030405", "number and time after a No, on the one that this copy had marked")
        Eq(T_Marks(w[2]), "none", "marks on this copy's own window after a No")
        T_Exit()
        Eq(Visible(w[1]) " " T_Prop(w[1], "Holder") " " Visible(w[3]) " " T_Prop(w[3], "Holder"), "0 4711 0 4711", "the other copy's windows after this copy's end, which shows its own")
        Eq(Visible(w[2]), 1, "this copy's own window after that")
    } finally {
        other.Destroy()
    }
    T_NewStart()
    Eq(T_Offered(w), "1 3", "offered once both copies are gone")
}
Test_WindowThatLostItsMarkInTheTrayIsOffered() {
    ; The other side: this copy has the setting on. The other one has brought its window back and hidden it again, and the mark is gone.
    w := Victim("plain", 100, 100, "mtt hidden again by another copy", "mtt with its mark")
    SetRunAsAdmin(1)
    HideAndStash(w[1]), HideAndStash(w[2])
    UnmarkWindow(w[1])
    T_LeaveHidden()
    Eq(SavedHwnds().Count " " T_Words(), "2 1", "records, and those with the word")
    T_NewStart()
    Eq(T_Offered(w), "1 2", "offered by the next start")
}
Test_AnotherAccountsCopyLeavesThePersonsMarks() {
    ; Elevated with somebody else's password and settings. The person's own list goes by the mark: without it the next start with the
    ; person's settings would give the window up.
    global whose, runAsAdminState
    was := whose, w := Victim("plain", 100, 100, "mtt marked for the person")[1]
    try {
        whose := T_Decide("elevated own-on"), runAsAdminState := 1
        T_LeftHidden(w)
        T_NewStart()
        Eq(T_Offered([w]), "1", "offered")
        OnRescueCancel()
        Eq(Tracked() " " T_Prop(w, "Holder") " " T_Prop(w, "Hidden"), "1 4712 20260102030405", "windows in the tray, number and time in the mark")
        Eq(SavedHwnds().Has(w) " " T_Words(), "1 0", "a record in this account's list, and records with the word")
        ClickTray(WM_LBUTTONUP)
        Eq(Visible(w) " " T_Marks(w), "1 none", "the window after a click")
    } finally {
        whose := was
    }
}
Test_TurningOnMarksWhatTheDialogOffers() {
    ; An elevated copy with another account's settings and list. guarded stands for the rights that this process does not have. The next
    ; copy reads the person's list, so only the mark tells it of these windows.
    global whose
    if (!T_NormalRights())
        return
    was := whose, w := Victim("plain", 100, 100, "mtt in another account's list", "mtt with an older mark")
    try {
        whose := T_Decide("elevated")
        HideAndStash(w[1]), T_LeftHidden(w[2])
        T_NewStart()
        Eq(T_Offered(w), "1 2", "test setup: offered")
        T_ForgetRecords()               ; read anew from here on: the entries of the dialog are not the records themselves any more
        Check(TakePersonsSetting(FindPerson(), true), "test setup: the person")
        whose.guarded := true
        SetRunAsAdmin(1)
        Eq(T_Marks(w[1]) " " (T_Prop(w[1], "Holder") == OwnNumber()), "mark and holder 1", "marks on the window of the list, and whether they are this copy's")
        Eq(T_Prop(w[2], "Holder"), 4712, "number on the window that had a mark")
        whose.guarded := false          ; after a No, or a start that has failed: first this, then the marks (SetRunAsAdmin)
        SetRunAsAdmin(0)
        Eq(T_Marks(w[1]) ", " T_Marks(w[2]) " " T_Prop(scriptGuiHwnd, "HandOver.v1"), "none, mark and holder 0", "marks on both, and this copy's number, after a No")
        Eq(T_Offered(w) " " SavedHwnds().Has(w[1]) " " T_Words(), "1 2 1 0", "offered, a record, records with the word after that")
        ; What the dialog offers is no record of this copy. A version without Run as Administrator would list a window twice that is twice in the file.
        Eq(HiddenState_Read().Length ": " T_SavedList(), "1: " w[1], "how many records in the file after that, and of which windows")
    } finally {
        CloseRescue()
        whose := was
    }
}
Test_RecordOfAnOfferedWindowGoesWithItsNewMark() {
    ; Nobody has answered the dialog when the new copy asks. It has taken one of the windows by the time it says DONE, and could not take the other.
    global T_Exits
    pair := T_Pair("offered record"), T_Play(pair, "normal"), SetRunAsAdmin(1)
    w := Victim("plain", 100, 100, "mtt offered and taken", "mtt offered and not taken")
    HideAndStash(w[1]), HideAndStash(w[2]), T_NewStart()
    Eq(T_Offered(w), "1 2", "test setup: offered")
    new := T_Copy(pair.protected, pair.protected)
    if (!T_Asks(new))
        return
    T_Takes(new, w[1])
    T_Exits := 0
    T_Post("Done.v1", new)
    T_Ending(1, "this copy does not end after DONE")
    Eq(T_SavedList(), String(w[2]), "records after DONE")
}
Test_StartForgetsWindowsThatClosedMeanwhile() {
    ; The start itself cannot be run here, so look in the source: right after Windows was told to say when a window closes.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(RegExMatch(code, 's)WINEVENT_OUTOFCONTEXT\s+, "Ptr"\)\n[^\n]*;[^\n]*\n    for procName, group in Groups\.Clone\(\)\n        for hwnd in group\.windows\.Clone\(\)\n            if \(!DllCall\("IsWindow", "Ptr", hwnd\)\)\n                UntrackWindow\(hwnd\)\n'), "a window that closed before that keeps its icon")
    ; And what that does: the record and the icon of such a window go.
    w := Victim("plain", 100, 100, "mtt closed during the start", "mtt still there")
    HideAndStash(w[1]), HideAndStash(w[2])
    UntrackWindow(w[1])
    Eq(Tracked() " " T_SavedList(), "1 " w[2], "windows in the tray and records")
    ; The same lines on closed windows without a record, as RescueOrphanedWindows() can leave them: one in a group with another window, one alone.
    ; The hook of this copy takes both away at first; that is waited for, so it cannot do the work of these lines later.
    gone := Victim("plain", 500, 100, "mtt closed before the hook", "mtt closed and alone")
    HideAndStash(gone[1]), HideAndStash(gone[2])
    WinClose(gone[1]), WinClose(gone[2])
    T_Wait(() => Tracked() == 1 && !DllCall("IsWindow", "Ptr", gone[1]) && !DllCall("IsWindow", "Ptr", gone[2]), "test setup: the windows do not close")
    Check(RegisterTrayGroup(gone[1], OnlyName(), A_AhkPath) && RegisterTrayGroup(gone[2], "mtt-test-gone.exe", A_AhkPath), "test setup: no icon in the tray")
    Eq(Tracked() " " T_Icons() " " T_SavedList(), "3 2 " w[2], "test setup: windows in the tray, icons and records")
    for procName, group in Groups.Clone()
        for hwnd in group.windows.Clone()
            if (!DllCall("IsWindow", "Ptr", hwnd))
                UntrackWindow(hwnd)
    Eq(Tracked() " " T_Icons() " " T_SavedList(), "1 1 " w[2], "windows in the tray, icons and records without the closed ones")
}
T_GetsAnotherWindow(handles*) {
    ; An offered window has closed, and Windows has given its handle to a window of another program. That comes only by chance, so here the
    ; entries of the dialog name another process.
    for entry in RescueDialogEntries()
        for hwnd in handles
            if (entry.hwnd == hwnd)
                entry.pid := ProcessExist()
}
T_StaleOffers() {
    ; Four offered windows. By now 1 and 3 are windows of other programs: 1 hides itself, and this copy has hidden 3. 2 is as it was, 4 has closed.
    w := Victim("plain", 100, 100, "mtt with another window's handle", "mtt still offered", "mtt with another window's handle, hidden here", "mtt closed while it is offered")
    for hwnd in w
        HideAndStash(hwnd)
    T_NewStart()
    Eq(T_Offered(w), "1 2 3 4", "test setup: offered")
    T_GetsAnotherWindow(w[1], w[3])
    WinShow(w[3]), HideAndStash(w[3])
    WinClose(w[4])
    T_Wait(() => !DllCall("IsWindow", "Ptr", w[4]), "test setup: the window does not close")
    Eq(T_Each(w, Visible) ", " T_Each(w, HwndToGroup) ", " T_Each(w, HasRecord), "0 0 0 0, 0 0 1 0, 1 1 1 1", "test setup: visible, in the tray, records")
    return w
}
T_Each(w, look) {
    out := ""
    for hwnd in w
        out .= (A_Index > 1 ? " " : "") (look(hwnd) ? 1 : 0)
    return out
}
HasRecord(hwnd) => SavedHwnds().Has(hwnd)
Test_StaleOfferGetsNoMark() {
    ; As in TurningOnMarksWhatTheDialogOffers. The second window shows that the marks are made.
    global whose
    if (!T_NormalRights())
        return
    was := whose, w := Victim("plain", 100, 100, "mtt with another window's handle", "mtt still offered")
    try {
        whose := T_Decide("elevated")
        HideAndStash(w[1]), HideAndStash(w[2])
        T_NewStart()
        Eq(T_Offered(w), "1 2", "test setup: offered")
        T_GetsAnotherWindow(w[1])
        Check(TakePersonsSetting(FindPerson(), true), "test setup: the person")
        whose.guarded := true
        SetRunAsAdmin(1)
        Eq(T_Marks(w[1]) ", " T_Marks(w[2]), "none, mark and holder", "marks on another program's window, and on the one that is still offered")
        whose.guarded := false
        SetRunAsAdmin(0)
    } finally {
        CloseRescue()
        whose := was
    }
}
Test_StaleOfferIsNotRestored() {
    w := T_StaleOffers()
    OnRescueRestoreAll()
    Eq(T_Each(w, Visible), "0 1 0 0", "visible after Restore All")
    Eq(T_Each(w, HwndToGroup) ", " T_Each(w, HasRecord), "0 0 1 0, 1 0 1 0", "in the tray, and records after Restore All")
}
Test_StaleOfferDoesNotGoToTheTray() {
    w := T_StaleOffers()
    WinShow(w[3])           ; its own program shows it: the record and the tray entry are still its own
    OnRescueCancel()
    Eq(T_Each(w, HwndToGroup), "0 1 1 0", "in the tray after Send All to Tray")
    Eq(T_Each(w, HasRecord), "1 1 1 0", "records after Send All to Tray")
}
Test_StaleOfferIsNotShownByTheExit() {
    w := T_StaleOffers()
    T_Exit()
    Eq(T_Each(w, Visible), "0 1 1 0", "visible after the exit")
    Eq(T_Each(w, HasRecord), "1 0 0 0", "records after the exit")
}
Test_OffInAnotherCopyEndsTheTries() {
    ; This copy has lost the task. Meanwhile the person switches Run on login on and off again in another one, between two looks of this
    ; one. That copy is played by the same function; what this one remembers is put back after it.
    pair := T_AsProtected("login off elsewhere"), list := T_PlayedTasks(pair.normal)
    try {
        T_Setting(0)
        list.refuse := 5
        Eq(T_AskFor(list), "5 5 none lost", "test setup: the task is lost")
        DeleteScheduledTask()
        whose.loginLost := true
        Eq(T_AskFor(list), "0 0 none not lost", "the next look after an Off in another copy")
        RegDeleteKey(SettingsKey("app", T_KEY()))
        list := T_PlayedTasks(pair.normal), list.refuse := 5
        Eq(T_AskFor(list), "5 5 none lost", "test setup: lost once more, after an uninstall")
        Eq(KeyTime(SettingsKey("app", T_KEY())), "", "the app's key, which must not come back")
    } finally {
        try RegDeleteKey(T_KEY())
    }
}
Test_ListOfAnotherAccountIsOnlyRead() {
    ; A protected copy with an administrator's account that is not the person's: the person's folder and that account's own, each with a list.
    global whose
    pair := T_AsProtected("two lists"), persons := T_SANDBOX "\of the person", own := T_SANDBOX "\of the administrator", place := own "\bilbospocketses\minimize-to-tray"
    w := Victim("plain", 100, 100, "mtt in the other list", "mtt in it and marked", "mtt in it and visible", "mtt in it and taken", "mtt in the person's list, too"), list := []
    folderOf := (sid) => own
    DirCreate(place), DirCreate(persons "\bilbospocketses\minimize-to-tray")
    whose.folder := persons, ResolveAppDataPaths()
    other := T_StandIn(4711)
    try {
        T_Setting(1)
        T_LeftHidden(w[2]), WinHide(w[1]), WinHide(w[4]), WinHide(w[5]), T_SetProp(w[4], "Holder", 4711), T_SetProp(w[4], "Hidden", 20260102030405)
        for hwnd in w
            list.Push(EntryFromWindow(hwnd))
        T_File(place "\hidden.json", JsonEncodeHiddenState(list)), T_File(HIDDEN_STATE_FILE, JsonEncodeHiddenState([list[5]]))
        before := FileRead(place "\hidden.json"), persons := FileRead(HIDDEN_STATE_FILE), T_ForgetRecords()
        Eq(OwnAccountsList(whose.sid, folderOf).Length " " OwnAccountsList("S-1-5-21-1-2-3-500", (sid) => T_SANDBOX "\nowhere").Length, "0 0", "records of the person's own account, and of one without a list")
        others := OwnAccountsList("S-1-5-21-1-2-3-500", folderOf)
        Eq(others.Length, 5, "records of the other account")
        RescueOrphanedWindows(others)
        Eq(T_Offered(w), "1 2 5", "offered, each once")
        ; Of these only the last is in the person's list. With the other account's records among its own, a hand-over that breaks off
        ; could bring a window back with the title and the time of that account's list (ComeBack).
        Eq(HiddenState_Records().Length, 1, "this copy's own records, those of the person's list")
        if (!IsObject(rescueGui))
            return
        Eq(T_Prop(w[1], "Holder") " " T_Prop(w[4], "Holder"), OwnNumber() " 4711", "number on a window of that list, and on the one that another copy has")
        OnRescueCancel()                        ; to the tray
        RestoreAll(OnlyName()), HideAndStash(w[1])
        T_LeaveHidden()
        Eq(Visible(w[1]) " " T_Marks(w[1]) " " Visible(w[5]), "0 mark and holder 1", "one that was hidden again, and one that was brought back")
        Eq(FileRead(place "\hidden.json") == before, true, "that account's list is as it was")
        Eq(FileRead(HIDDEN_STATE_FILE) == persons, true, "the person's list is as it was")
        ; Nothing else tells of a window: the person's list is empty, and no window without another holder has a mark.
        T_File(HIDDEN_STATE_FILE, JsonEncodeHiddenState([])), T_ForgetRecords(), UnmarkWindow(w[1])
        RescueOrphanedWindows(OwnAccountsList("S-1-5-21-1-2-3-500", folderOf))
        Eq(T_Offered(w), "1", "offered when that list alone tells of it")
        whose.folder := ""
        Eq(OwnAccountsList("S-1-5-21-1-2-3-500", folderOf).Length, 0, "records for a copy that uses its own folder")
    } finally {
        other.Destroy(), CloseRescue()
        whose.folder := "", ResolveAppDataPaths()
        try RegDeleteKey(T_KEY())
    }
}
Test_SettingThatWasNotWrittenIsOffAgain() {
    ; Windows did not let this copy write it: nobody is asked for anything, and the person is told.
    T_Play(T_Pair("not written"), "normal"), was := whose.Clone(), asked := 0
    ask(line, how := "") {
        asked++
        return { done: true, error: 0 }
    }
    SetRunAsAdmin(1)
    said := T_Said(() => TurnOn(was, ask, false))
    Eq(asked " " IsRunAsAdminEnabled() " " (whose.turningOn ? "waits" : "free"), "0 0 free", "questions, the setting, the entry in the menu")
    Check(InStr(said, AdminText("off again", 5)), "message: " said)
    ; Only the compiled app writes the setting, so look in the source whether it asks for it by itself.
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "TurnOn(was, ask := AskForRights, isWritten := !A_IsCompiled || ReadRegistryRunAsAdmin(whose.adminRoot), compiled := A_IsCompiled) {"), "nobody reads the setting back")
}
Test_TurningOnFindsThePerson() {
    ; Whose setting it is, asked by the entry in the menu itself.
    T_Play(T_Pair("who it is"), "normal"), whose.sid := ""
    said := T_Said(() => HandleRunAsAdminToggle(1))
    Eq(whose.sid " " IsRunAsAdminEnabled() " '" said "'", UserSid() " 1 ''", "the person, the setting, message")
    SetRunAsAdmin(0)
}
Test_FolderMattersOnlyToACopyThatUsesIt() {
    ; The person is one without a folder here. An elevated copy will use it; a normal one that runs as another account only asks Windows.
    T_Play(T_Pair("no folder"), "normal")
    for elevated in [true, false] {
        whose.sid := "", rights := elevated, answer := ""
        said := T_Said(() => answer := TakePersonsSetting({ sid: T_Sid(), error: 0 }, rights))
        Eq((answer ? "may" : "may not") " " whose.sid, elevated ? "may not " : "may " T_Sid(), "turning on, " (elevated ? "elevated" : "with normal rights"))
        Check(elevated ? InStr(said, AdminText("off again", 2)) : said == "", "message, " (elevated ? "elevated" : "with normal rights") ": " said)
    }
}
Test_SuiteStaysAwayFromRealWindows() {
    ; Elevated and with the person's setting on, the app would take the person's real list.
    whose.adminRoot := T_KEY(), key := StrReplace(SettingsKey("app", T_KEY()), "HKEY_CURRENT_USER\"), isShut := false
    Eq(T_Refusal(true, T_KEY), "", "refuses for a setting that was never set")
    try {
        for setting in [1, 0] {
            T_Setting(setting)
            Eq((T_Refusal(true, T_KEY) != "") " " (T_Refusal(false, T_KEY) != ""), setting " 0", "refuses, elevated and with normal rights; setting " setting)
        }
        T_KeyRights(key, "D:(D;;KR;;;WD)(A;;KA;;;WD)"), isShut := true
        Check(T_Refusal(true, T_KEY) != "", "it does not refuse for a setting that it may not read")
    } finally {
        if (isShut)
            T_KeyRights(key, "D:(A;;KA;;;WD)")
        try RegDeleteKey(T_KEY())
    }
    Eq(T_Refusal(true, () => ""), "", "refuses when nobody knows the person: the app takes its own account's settings then")
    code := FileRead(A_ScriptFullPath, "UTF-8"), asks := InStr(code, "T_Refusal()")
    for what in ["FileDelete(", "DirCreate(", "EnvSet(", "FileAppend(", "`n#Include"]
        Check(asks && asks < InStr(code, what), "the suite asks only after " what)
}
; Rows for the grades of unit 3.
Test_NewFileIsReadBackAndTriedFiveTimes() {
    ; What WriteNew() is given here is other bytes at the writing than at the comparison, as if the disk had changed them.
    programs := T_Programs("read back"), place := T_Place(programs), me := T_File(programs "\me.exe", "program"), path := programs "\new.bin"
    right := Buffer(4, 65), wrong := Buffer(4, 66), asked := 0, spoiled := 1, renames := 0, refused := 0, code := 0, bytes := { Size: 4 }
    bytes.DefineProp("Ptr", { get: (*) => (asked += 1, (Mod(asked, 2) && asked < 2 * spoiled) ? wrong.Ptr : right.Ptr) })
    Refuse(from, to, replace) {
        if (to = place "\source.txt" && ++renames <= refused)
            throw OSError(32)
        RenameFile(from, to, replace)
    }
    try {
        try WriteNew(path, bytes)
        catch OSError as e
            code := e.Number
        Eq(code, 13, "answer when something else is read back")        ; ERROR_INVALID_DATA
        asked := 0, spoiled := 4, code := 0
        try Tries((*) => WriteNew(path, bytes))
        catch OSError as e
            code := e.Number
        Eq(code " " asked // 2 " " FileRead(path, "CP0"), "0 5 AAAA", "answer, tries and file when the fifth is right")
        for often, wanted in Map(4, "0 ", 5, "32 source") {
            renames := 0, refused := often
            Eq(T_WriteCopy(programs, me, Refuse) ", " renames, wanted ", 5", "answer and tries when source.txt is refused " often " times")
        }
    } finally {
        DirDelete(programs, true)
    }
}
Test_FailedFirstMakingLeavesNothing() {
    ; What was there before stays, and so does what another copy uses. Which failures come here: MakingTheCopyComesBeforeItsLoginTask.
    programs := T_Programs("first making"), top := programs "\minimize-to-tray-protected", place := T_Place(programs), exe := place "\minimize-to-tray.exe", me := T_File(programs "\me.exe", "program")
    refused := ""
    Refuse(from, to, replace) {
        if (to = refused && InStr(from, "\new-"))
            throw OSError(32)
        RenameFile(from, to, replace)
    }
    make(program, where) {
        ; Returns the answer, the number of new folders, and the files there before and after the removal.
        refused := where, made := [], answer := WriteProtectedCopy(T_Sid(), program, (*) => programs, T_OwnRights, Refuse, made)
        before := T_Names(place)
        return answer.error " " answer.step ", " made.Length " new, " before " -> " (RemoveNewCopy(made), T_Names(place))
    }
    try {
        for where, wanted in Map(exe, "32 exchange, 3 new, data", place "\source.txt", "32 source, 3 new, data minimize-to-tray.exe", "", "0 , 3 new, data minimize-to-tray.exe source.txt") {
            Eq(make(me, where), wanted " -> ", "a first copy, failure " A_Index)
            Eq(T_Names(programs), "me.exe", "left in the folder above, failure " A_Index)
        }
        MakeFolder(top, T_OwnRights(T_Sid()).top), DirCreate(top "\S-1-5-21-1-2-3-1002")      ; top as the app makes it, or that folder loses all its rights
        Eq(make(me, exe), "32 exchange, 2 new, data -> ", "beside somebody else's folder")
        Eq(T_Names(top), "S-1-5-21-1-2-3-1002", "somebody else's folder")

        Eq(T_WriteCopy(programs, me), "0 ", "test setup: a copy from before")
        Eq(make(me, exe), "32 exchange, 0 new, data minimize-to-tray.exe source.txt -> data minimize-to-tray.exe source.txt", "over a copy from before")
        DirDelete(top, true)

        made := []
        Eq(WriteProtectedCopy(T_Sid(), A_AhkPath, (*) => programs, T_OwnRights, , made).error " " made.Length, "0 3", "test setup: a new copy")
        T_File(place "\new-1.exe", "another copy writes")
        RemoveNewCopy(made)
        Eq(T_Names(place), "data minimize-to-tray.exe new-1.exe source.txt", "files while another copy writes there")
        FileDelete(place "\new-1.exe")
        w := VictimOf(exe, "plain", 100, 100, ["mtt new copy that runs"])[1]
        RemoveNewCopy(made)
        Eq(T_Names(place), "data minimize-to-tray.exe source.txt", "files while the new program runs")
        Check(DllCall("IsWindow", "Ptr", w), "test setup: the new program does not run")
    } finally {
        for pid in T_Pids
            ProcessClose(pid), ProcessWaitClose(pid, 60)
        DirDelete(programs, true)
    }
}
Test_ProtectedCopyLooksAfterTheLoginTask() {
    ; Each place that has to. The task there names a program that is gone. This process has no right to make the new one, so afterwards
    ; the old one is not there any more; at a place that forgets it, it still is. The two places with nobody else to say so tell that it is
    ; lost, before the program starts; the end says nothing.
    global runAsAdminState, runOnLoginState
    if (!T_NormalRights())
        return
    pair := T_Pair("login places"), gone := T_SANDBOX "\gone.exe", messages := "", last := 0, lost := AdminText("login lost"), key := "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
    ready(setting) {
        T_Setting(setting), T_LoginTask(gone)
        Eq(T_TaskAfter(), gone ", 0", "test setup: the task")
        whose.sid := UserSid()
    }
    changed(what) => Check(!InStr(T_TaskAfter(), gone), "the login task is still the old one: " what)
    look() {
        if ((box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())) && box != last) {
            messages .= (InStr(WinGetText(box), lost) ? "lost, task " : "another, task ") T_TaskAfter() "; "
            PostMessage(0x0010, 0, 0, , last := box)
        }
    }
    atRest() {
        LookAtSetting()
        Sleep(300)              ; the message comes in a thread of its own, and T_Said() closes it
    }
    try {
        w := T_BecomeRest(pair, "mtt while the login task changes")
        ready(1), LookAtSetting()
        Eq(T_TaskAfter(), gone ", 0", "the task while the rest sees the setting on")
        ready(0), said := T_Said(atRest), changed("the rest sees the setting go off")
        Check(InStr(said, lost), "the rest does not say that the task is lost: " said)
        ready(1), T_Exit("Close")
        Eq(T_TaskAfter(), gone ", 0", "the task after an end with the setting on")
        T_PlayNobody(), T_Play(pair, "protected"), whose.adminRoot := key

        ready(0), runAsAdminState := 1
        HandleRunAsAdminToggle(0, , true), changed("the setting is turned off in its menu")
        T_File(pair.normal, "Windows cannot start this")
        ready(0), SetTimer(look, 50)
        LeaveAtOnce(true), SetTimer(look, 0)
        Eq(messages, "lost, task none; another, task none; ", "it starts with the setting off; its messages, the second one when the program is to start")
        ready(0), said := T_Said(() => T_Exit("Close")), changed("it ends with the setting off")
        Eq(said, "", "message while it ends")
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
    } finally {
        SetTimer(look, 0)
        DeleteTask(SCHED_TASK_NAME)
        runOnLoginState := 0, UpdateRunOnLoginUI()
        try RegDeleteKey(key)       ; not whose.adminRoot, which T_PlayNobody() sets back to the user's own
    }
}
Test_ProtectedCopySaysThatItsLoginTaskIsRefused() {
    ; At its start, where nobody has clicked. The task is a real one that starts the normal copy, which is there. The protected copy wants one with
    ; highest rights for itself, and this process has no right to make that. Only the rights in the text are played.
    global runOnLoginState, runAsAdminState, aboutRunOnLoginCb
    if (!T_NormalRights())
        return
    pair := T_Pair("login start refused"), place := pair.programs "\minimize-to-tray-protected\" UserSid()
    DirMove(pair.place, place, "R")
    pair.place := place, pair.protected := place "\minimize-to-tray.exe"
    T_Play(pair, "protected"), whose.copyOf := whose.sid := UserSid(), whose.adminRoot := T_KEY()
    try {
        T_Setting(1), T_LoginTask(pair.normal), runAsAdminState := 1, runOnLoginState := 1, aboutRunOnLoginCb := { Value: 1 }, UpdateRunOnLoginUI()
        said := T_DiagLog(() => FollowLoginTask(false, true, , , true))
        Check(InStr(said, "LOGIN the login task could not be changed: error "), "test setup: Windows has not refused the task: <" said ">")
        StrReplace(said, "TOLD ", , , &times)
        Eq(times " " T_Told(said), "1 " T_RefusedText(true), "notifications and text")
        Eq(runOnLoginState " " T_RunEntry() " " aboutRunOnLoginCb.Value, "0 0 0", "Run on login, in the menu and in About; the old task is gone")
    } finally {
        T_DeleteLoginTask()
        try RegDeleteKey(T_KEY())
        aboutRunOnLoginCb := 0, runOnLoginState := 0, runAsAdminState := 0
        UpdateRunOnLoginUI()
    }
}
Test_MakingTheCopyComesBeforeItsLoginTask() {
    ; The making fails here for want of rights: the person's task stays as it is. The steps after that need an elevated program (a probe
    ; of its own), so look in the source for their order.
    if (!T_NormalRights())
        return
    pair := T_Pair("login order"), T_Play(pair, "normal"), whose.sid := UserSid(), whose.guarded := true
    try {
        T_LoginTask(pair.normal)
        Check(MakeAndStart(), "test setup: the protected copy was made")
        Eq(T_TaskAfter(), pair.normal ", 0", "the person's task after a failure")
    } finally {
        DeleteTask(SCHED_TASK_NAME)
    }
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r"), at := InStr(code, "`nMakeAndStart() {"), code := SubStr(code, at, InStr(code, "`n}", , at) - at), at := 0
    for step in ['LoginTaskIsElevated(MyPath()) && (code := SetLoginTask(, "off"))', "DeleteTask(RemovalTaskName(whose.sid))", "WriteProtectedCopy(whose.sid, , whose.programs, , , made, held).error"
        , 'return (RemoveNewCopy(made), LoginTaskIsElevated(MyPath()) && SetLoginTask(, "off"), code)', "code := SetLoginTask())", "return (RemoveNewCopy(made), code)", "StartHidden("
        , 'SetLoginTask(, "off"), RemoveNewCopy(made), ErrorNumber(e)', "EndRemovals(held)", "} finally`n        Release(held)"] {
        next := InStr(code, step, , at + 1)
        Check(next, "not in its place: " step)
        at := next ? next : at
    }
}
; Rows for turning off, the update and the link in a protected copy. StartNormal() is played where a real task of the app, a real
; browser or a question by Windows would come; its own rows use a task of the suite's own.
T_KEY() => "HKEY_CURRENT_USER\Software\mtt-test-" ProcessExist()
Test_TextsAboutTurningOff() {
    reason := " Windows says: " RTrim(RegExReplace(OSError(5).Message, "^\(5\) "), " `r`n"), folder := "C:\Program Files\minimize-to-tray-protected\S-1-5"
    Eq(AdminText(4, 5), "Run as Administrator could not be turned off, because minimize-to-tray could not restart with normal rights. It is still on. Please try again." reason, "message 4")
    Eq(AdminText("login lost", 5), "Run on login is off now, because Windows did not accept its new task. Please switch it on again in the menu of minimize-to-tray." reason, "message about the lost login task")
    Eq(AdminText(5, 0, folder), "The administrator copy could not be removed without permission. It is started by nothing; you can delete it: " folder, "message 5")
    Eq(AdminText(6, 0, "https://a.example/b"), "The browser could not be opened with normal rights. The address is: https://a.example/b", "message 6")
}
Test_TurningOffInAProtectedCopyGoesOn() {
    ; Until the program it was made from asks for the windows. A copy that only had the rights ends as before.
    global runAsAdminState, cleanupRestoreOnExit
    pair := T_Pair("turning off"), started := "", during := "", answer := 0
    start(purpose, program) {
        started .= purpose " " program " ", during := T_AdminEntry()
        return answer
    }
    try {
        for row in [["protected", 0, "goes on", 0, 1, false], ["protected", 5, "goes on", 1, 1, true], ["normal", 0, "0x0", 0, 0, false], ["normal", 5, "goes on", 1, 1, true]] {
            T_Play(pair, row[1]), whose.guarded := true, whose.persons := true, runAsAdminState := 0, cleanupRestoreOnExit := true, started := "", answer := row[2], end := ""
            what := ", " row[1] ", answer " row[2]
            said := T_Said(() => end := T_Ends(() => RelaunchNonElevated(true, start), "no end and no going on"))
            Eq(end, row[3], "this copy" what)
            Eq(started, "source " pair.normal " ", "what is started" what)
            Eq(during " " T_AdminEntry(), "gray free", "the entry during the start and after it" what)
            Eq(IsRunAsAdminEnabled() " " cleanupRestoreOnExit, row[4] " " row[5], "the setting, and whether its end shows the windows" what)
            Check(row[6] ? InStr(said, AdminText(4, 5)) : said == "", "message" what ": " said)
        }
        T_Play(pair, "protected"), runAsAdminState := 0, started := "", answer := 0
        FileDelete(pair.normal)
        said := T_Said(() => end := T_Ends(() => RelaunchNonElevated(true, start), "no end without a source"))
        Eq(end " '" started "' " IsRunAsAdminEnabled() " " cleanupRestoreOnExit, "0x0 '' 0 1", "source gone: end, started, setting, windows")
        Check(InStr(said, AdminText("3, off", 0, pair.normal)), "source gone: message " said)
        FileDelete(pair.place "\source.txt")
        said := T_Said(() => end := T_Ends(() => RelaunchNonElevated(true, start), "no end and no going on"))
        Eq(end " '" started "' " IsRunAsAdminEnabled(), "goes on '' 1", "source unknown: end, started, setting")
        Check(InStr(said, AdminText(4, 2)), "source unknown: message " said)
    } finally {
        cleanupRestoreOnExit := true
    }
}
Test_NormalCopyLetsTheProtectedOneGo() {
    pair := T_Pair("lets go"), T_Play(pair, "normal"), asked := "", byTask := false, answer := { done: true, error: 0 }, during := ""
    ask(line, how := "") {
        asked .= line (how == "" ? "" : " and waits"), during := T_AdminEntry()
        return answer
    }
    letGo(what, wanted, text := "") {
        asked := ""
        said := T_Said(() => LetProtectedCopyGo(ask, () => byTask))
        Eq(asked, wanted, "what Windows is asked for, " what)
        Check(text == "" ? said == "" : InStr(said, text), "message, " what ": " said)
    }
    question := '"' pair.protected '"', refused := AdminText(5, 0, pair.place)
    letGo("a Yes", question)
    Eq(during " " T_AdminEntry(), "gray free", "the entry during the question and after it")
    answer := { done: false, error: 0 }, letGo("a No", question, refused)
    answer := { done: false, error: 5 }, letGo("a failure", question, refused)
    byTask := true, letGo("the login task has started it", "")
    byTask := false, running := T_Copy(pair.protected, pair.protected)
    letGo("one that runs", "")
    T_EndCopy(running)
    whose.sid := "", letGo("nobody knows the person", "")
    whose.sid := T_Sid(), FileDelete(pair.protected), letGo("no protected copy there", "")
    Eq(RunLoginTask() ? 1 : 0, 0, "a login task that is not there starts nothing")
}
Test_ProtectedCopySeesItsSettingChange() {
    ; By another copy, by the uninstall, or by its own question about the source.
    global runAsAdminState, handOver
    if (!T_NormalRights())
        return
    pair := T_Pair("own setting"), T_Play(pair, "protected"), whose.adminRoot := T_KEY(), key := T_KEY(), end := ""
    look(setting, shown) {
        T_Setting(setting), runAsAdminState := shown
        end := T_Ends(LookAtOwnSetting, "no end and no going on")
        return end " " IsRunAsAdminEnabled()
    }
    try {
        for row in [[1, 1, "goes on 1"], [0, 1, "goes on 0"], [0, 0, "goes on 0"], [1, 0, "goes on 1"]]
            Eq(look(row[1], row[2]), row[3], "end and what the menu shows, setting " row[1] ", shown before " row[2])
        whose.turningOn := true
        Eq(look(0, 1), "goes on 1", "while it is being changed here")
        whose.turningOn := 0, handOver := { to: 0, pid: 0, given: [], offered: [] }
        Eq(look(0, 1), "goes on 1", "while the windows are with another copy")
        handOver := 0
        RegWrite("x", "REG_SZ", key "\Software\something else", "x"), RegDeleteKey(SettingsKey("app", key)), runAsAdminState := 1
        Eq(T_Ends(LookAtOwnSetting, "no end after the uninstall"), "0x0", "after the uninstall")
        T_Setting(1), runAsAdminState := 1, FileDelete(pair.normal)
        T_Said(() => end := T_Ends(AskAboutSource, "no end after a Yes"), 6)
        Eq(end " " IsRunAsAdminEnabled(), "0x0 0", "a Yes to the question about the source: end, and what this copy takes the setting for")
    } finally {
        handOver := 0
        try RegDeleteKey(key)
    }
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), 'SetTimer(LookAtOwnSetting, whose.copyOf != "" ? 1000 : 0)'), "nobody looks at the setting")
}
Test_EndOfANormalStartIsAwaited() {
    ; The task stays as long as the program runs, and its end is told once.
    whose.sid := UserSid(), name := "minimize-to-tray-test-" whose.sid, own := (*) => "", ends := 0
    told() {
        ends++
    }
    try {
        Eq(StartNormal("test", A_ComSpec, "/d /c exit 3", own, told) " " ends, "0 0", "answer, and ends told by then")
        T_Wait(() => ends, "the end of a program that ends at once")
        Eq(TaskIsThere(name), 0, "its task afterwards")
        ends := 0
        if (!StartNormal("test", T_SANDBOX "\no such program.exe", , own, told))      ; else Windows has said so at once
            T_Wait(() => ends, "the end of a program that is not there")

        ends := 0
        StartNormal("test", A_AhkPath, '"' T_VICTIM '" plain 100 100 "mtt awaited by its task"', own, told)
        if (T_Wait(() => WinExist("mtt awaited by its task"), "the program does not come")) {
            T_Pids.Push(pid := WinGetPID("mtt awaited by its task"))
            Sleep(1000)
            Eq(ends " " TaskIsThere(name), "0 1", "ends told and task while it runs")
            ProcessClose(pid)
            T_Wait(() => ends, "the end of a program that was running")
        }
        Sleep(600)
        Eq(ends " " TaskIsThere(name), "1 0", "ends told and task after it")
    } finally {
        DeleteTask(name)
    }
}
Test_SecondClickStartsNothing() {
    ; The second start of one purpose comes while the first is being made.
    whose.sid := UserSid(), name := "minimize-to-tray-test-" whose.sid, second := "", missing := T_SANDBOX "\no such program.exe"
    again(*) {
        if (second == "")
            second := StartNormal("test", missing, , (*) => "")
        return ""
    }
    try {
        Eq(StartNormal("test", A_ComSpec, "/d /c exit 0", again) " " second, "0 0", "answers of the first start and the second")
        Eq(StartNormal("test", missing, , (*) => ""), 2, "answer of one after that")
    } finally {
        DeleteTask(name)
    }
}
Test_UpdateHelperOfAProtectedCopy() {
    ; It is the one of the installed app, and this copy writes, makes and deletes nothing of the person's.
    pair := T_Pair("helper"), T_Play(pair, "protected"), helper := T_File(pair.programs "\normal\updater-helper.exe", ""), calls := [], refuse := 0, answers := []
    start(purpose, program, arguments, rights := 0, onEnd := 0) {
        calls.Push({ what: purpose " " program, file: RegExMatch(arguments, '^' purpose ' "([^"]+)"', &m) ? m[1] : "none in " arguments, rest: RegExReplace(arguments, '^\w+ "[^"]*" '), onEnd: onEnd })
        return refuse
    }
    check_() => RunUpdateHelper("check", '"1.2.3"', (answer) => answers.Push(answer.status " " answer.version), start) ? 1 : 0
    DirDelete(APP_DATA_DIR, true)
    try {
        Eq(check_() " " check_() " " calls.Length, "1 1 1", "answers of two calls, and how many helpers")
        Eq(calls[1].what " " calls[1].rest, "check " helper ' "1.2.3"', "what is started")
        Check(InStr(calls[1].file, APP_DATA_DIR "\update-check-" ProcessExist() "-") == 1 && RegExMatch(calls[1].file, "-\d+\.txt$"), "the answer's file: " calls[1].file)
        Eq(DirExist(APP_DATA_DIR), "", "the person's folder, which this copy does not make")
        DirCreate(APP_DATA_DIR), T_File(calls[1].file, "ok`n1.2.4`nnotes")
        calls[1].onEnd.Call()
        Eq(answers.Length " " answers[1], "1 ok 1.2.4", "answer")
        Check(FileExist(calls[1].file), "this copy has deleted the person's file")
        Sleep(50)
        Eq(check_(), 1, "the next one")
        Check(calls[2].file != calls[1].file, "the next answer comes in the same file")
        calls[2].onEnd.Call()
        Eq(answers[2], "error ", "an end without a file")
        refuse := 5, both := ""
        said := T_DiagLog(() => both := check_() " " check_())
        Eq(both " " calls.Length, "0 0 4", "answers of two calls when Windows starts none, and how many tries")
        StrReplace(said, "UPDATE-CHECK failed: updater-helper.exe did not start: error 5`n", , , &lines)
        Eq(lines, 2, "lines in the log about that")
        refuse := 0
        Eq(check_(), 1, "one after that"), calls[5].onEnd.Call()
        FileDelete(helper)
        Eq(check_() " " calls.Length, "0 5", "no helper beside the installed app")
        FileDelete(pair.place "\source.txt")
        Eq(PathOfHelper() check_(), "0", "nobody knows where the installed app is")
    } finally {
        DirCreate(APP_DATA_DIR)
        for call in calls
            try FileDelete(call.file)
    }
}
Test_InstallingFromAProtectedCopy() {
    global UpdateVersion := "9.9.9"
    pair := T_Pair("apply"), T_Play(pair, "protected"), started := "", answer := 0, closes := false, done := { status: "ok", version: "9.9.9", text: "" }
    start(purpose, program, arguments) {
        started := purpose " " program " " arguments
        if (closes)
            CloseUpdateDialog()
        return answer
    }
    install() {
        ShowUpdateDialog()
        updateGui.installWanted := true, updateGui.btnUpdate.Enabled := false, end := ""
        said := T_Said(() => end := T_Ends(() => OnUpdateDownloaded(done, start), "no end and no going on"))
        return end "|" said
    }
    try {
        Eq(install(), "0x0|", "end, and no message, when the helper runs")
        Eq(started, "apply " pair.programs "\normal\updater-helper.exe apply " ProcessExist() ' "' APP_DATA_DIR '\update-apply.txt"', "what is started")
        answer := 5, got := install()
        Check(InStr(got, "goes on|") && InStr(got, "could not be installed") && InStr(got, OSError(5).Message), "when it does not start: " got)
        Eq(updateGui.btnUpdate.Enabled, 1, "Update now can be pressed")
        closes := true
        Eq(install(), "goes on|", "when it does not start and the dialog was closed meanwhile")
    } finally {
        CloseUpdateDialog()
    }
}
Test_VersionOfAnotherFormIsNoAnswer() {
    for version, wanted in Map("1.2.3", "ok 1.2.3", "1.2.3-beta.1+7", "ok 1.2.3-beta.1+7", "1.2.3.4", "ok 1.2.3.4", "", "ok "
        , '1.2.3" apply 7 "', "error ", "1.2.3 x", "error ", "..\1.2.3", "error ", "1", "error ", "1.2.3-", "error ") {
        answer := ParseHelperResult("ok`n" version "`nnotes")
        Eq(answer.status " " answer.version, wanted, "answer with the version '" version "'")
    }
}
Test_AddressOpensWithNormalRights() {
    T_Play(T_Pair("address"), "protected"), started := "", answer := 0
    start(purpose, program, arguments) {
        started := purpose " " program " " arguments
        return answer
    }
    Eq(T_Said(() => OpenAddress("https://a.example/b", start)), "", "message when the browser opens")
    Eq(started, "link " A_WinDir '\explorer.exe "https://a.example/b"', "what is started")
    answer := 5
    Check(InStr(said := T_Said(() => OpenAddress("https://a.example/b", start)), AdminText(6, 0, "https://a.example/b")), "message when it does not: " said)
    ; The suite opens no browser, so look in the source for the one address and for whatever else is run.
    runs := ""
    Loop Parse FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`n", "`r" {
        if (RegExMatch(RegExReplace(A_LoopField, "(^|\s);.*$"), "(?<![A-Za-z.])(?:Run|open)\((.*)", &m))
            runs .= SubStr(m[1], 1, 14) "|"
    }
    Eq(runs, "'explorer.exe |address)|Format('`"{1}`" |Format('`"{1}`" |", "what the app runs itself")
}
Test_LeftOverOneShotTasksAreDeleted() {
    ; At the start of a protected copy and when it leaves. The names are those of a person that does not exist.
    global SCHED_TASK_NAME
    own := SCHED_TASK_NAME, pair := T_Pair("left over tasks"), names := "", key := T_KEY()
    T_Play(pair, "protected"), whose.adminRoot := key
    DeleteOneShotTasks((name) => names .= StrReplace(name, T_Sid(), "S") " ")
    Eq(names, "minimize-to-tray-source-S minimize-to-tray-check-S minimize-to-tray-download-S minimize-to-tray-apply-S minimize-to-tray-link-S ", "names")
    SCHED_TASK_NAME := "minimize-to-tray-check-" T_Sid()
    try {
        T_Setting(0)
        for way in [["the start", () => GoOnHere("run")], ["leaving", () => T_Exit("Close")]] {
            T_LoginTask(A_AhkPath)
            Eq(TaskIsThere(SCHED_TASK_NAME), 1, "test setup: a task")
            way[2].Call()
            Eq(TaskIsThere(SCHED_TASK_NAME), 0, "a task that was left over, after " way[1])
        }
        T_Wait(T_RemovalHasEnded, "test setup: the removal still runs")
    } finally {
        DeleteTask(SCHED_TASK_NAME)
        SCHED_TASK_NAME := own
        try RegDeleteKey(key)
    }
}
; Rows for two protected copies at once. This process plays one of them; the other is a process of its own (T_Copy), or a file held
; open that stands for its lock. The looks are DecideStart() with the app's real questions, as StartAnswer() asks them.
T_Look() => DecideStart({ elevated: true, elevating: false, failed: false, copyOf: whose.copyOf, on: false, guarded: true, waits: (*) => false, mine: (*) => false
    , setting: (*) => SettingState(whose.adminRoot), another: (*) => OtherCopyRuns(false), source: (*) => SourceState() })
T_OwnLock(pair) => pair.place "\data\start.lock"
T_IsFree(path) {
    ; Whether another copy could take this lock now.
    try lockFile := FileOpen(path, "w -rwd")
    catch OSError
        return 0
    lockFile.Close()
    return 1
}
T_AsProtected(name) {
    ; This copy as a protected one with a setting of its own to play with.
    pair := T_Pair(name), T_Play(pair, "protected"), whose.adminRoot := T_KEY(), whose.source := pair.normal
    return pair
}
Test_NextProtectedCopyWaitsForTheOneThatStarts() {
    ; The one before has looked twice, holds its lock and has no stub window yet; the setting goes off. This one must not look now.
    pair := T_AsProtected("two starts"), held := 0
    try {
        T_Setting(0)
        before := T_Copy(pair.protected, pair.protected)
        WinSetTitle("not yet", "ahk_id " before.stub)
        Eq(T_Look(), "leave", "test setup: the answer while the other one has no stub window")
        held := FileOpen(T_OwnLock(pair), "w -rwd")
        SetTimer(ItsStubStands, -500)
        since := A_TickCount
        TakeLocks(false, true)
        Check(!held && A_TickCount - since >= 400, "this copy did not wait")
        Eq(T_Look(), "end", "the answer after that")
        Eq(T_IsFree(T_OwnLock(pair)), 0, "this copy has the lock now; another could take it")
    } finally {
        if (held)
            held.Close()
        try RegDeleteKey(T_KEY())
    }

    ItsStubStands() {
        WinSetTitle("minimize-to-tray-stub", "ahk_id " before.stub)
        held.Close(), held := 0
    }
}
Test_StartKeepsItsLockUntilItCanBeSeen() {
    pair := T_AsProtected("keeps its lock")
    TakeLocks(false, true)
    ReplaceRunningCopy()
    Eq(T_IsFree(T_OwnLock(pair)) " " T_IsFree(APP_DATA_DIR "\start.lock"), "0 1", "free after the others are closed: its own lock, the person's")
    ; What gives it back is the start itself, which cannot be run here, so that stands in the source; also that a change since the last look is seen.
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "`r")
    Check(InStr(code, "    scriptGuiHwnd := scriptGui.Hwnd`n    whose.lock := 0 "), "the stub window does not give the lock back")
    Check(InStr(code, '    runAsAdminState := (whose.copyOf != "") ? 1 : ReadRegistryRunAsAdmin()'), "a setting that goes off after the last look is not seen")
}
Test_CopyThatIsEndingDoesNotCount() {
    ; The other order: one has begun to end, and the setting goes off after its last look. The next one does everything.
    pair := T_AsProtected("one that ends"), signs := ""
    try {
        T_Setting(0)
        ends := T_Copy(pair.protected, pair.protected)
        Eq(OtherCopyRuns(false) " " T_Look(), "1 end", "beside one that runs")
        T_SetProp(ends.stub, "Ending", 1)
        Eq(OtherCopyRuns(false) " " T_Look(), "0 leave", "beside one that is ending")
        T_EndCopy(ends)

        ; And this one as the one that ends: whoever starts at the moment of its last reading does not count on it any more.
        T_Setting(1)
        whose.DefineProp("adminRoot", { get: (*) => (signs .= T_Prop(scriptGuiHwnd, "Ending"), T_KEY()) })
        T_Exit("Close")
        Check(signs != "" && !InStr(signs, "0"), "the sign at each reading of the setting during the end: '" signs "'")
    } finally {
        whose.DefineProp("adminRoot", { value: T_KEY() })
        try RegDeleteKey(T_KEY())
    }
}
Test_OnlyTheLastOneLeaves() {
    ; The path has a percent sign, so nothing is started that removes the folder: what goes here is what Leaving() does itself.
    if (!T_NormalRights())
        return
    pair := T_AsProtected("100% of them"), source := pair.place "\source.txt", whose.sid := UserSid()
    try {
        T_Setting(0), T_LoginTask(pair.normal)
        stays := T_Copy(pair.protected, pair.protected)
        T_Exit("Close")
        Check(FileExist(source), "it leaves although another protected copy runs")
        T_SetProp(stays.stub, "Ending", 1)
        T_Exit("Close")
        Check(!FileExist(source), "source.txt is still there after the last one has left")
        Eq(SourceState() " " T_AfterOn(), "other start source", "a copy that has waited: the source, and its answer when the setting is on again")
        said := T_Said(() => T_Exit("Close"))
        Eq(said " " T_TaskAfter(), " " pair.normal ", 0", "leaving once more: messages, and the login task, which was right already")
        whose.source := ""
        Eq(SourceState(), "unknown", "a copy that never knew its source")
    } finally {
        DeleteTask(SCHED_TASK_NAME)
        try RegDeleteKey(T_KEY())
    }

    T_AfterOn() {
        T_Setting(1), answer := T_Look(), T_Setting(0)
        return answer
    }
}
Test_SourceIsStartedByOneOfTwo() {
    ; Both start with the setting off. The first one has the lock and starts the source; the second one finds it running.
    pair := T_AsProtected("one source"), held := 0, first := 0
    try {
        T_Setting(0)
        held := FileOpen(T_OwnLock(pair), "w -rwd")
        SetTimer(FirstOneIsDone, -300)
        TakeLocks(false, true)
        Eq(T_Look(), "leave", "the answer")
        Eq(T_Said(() => LeaveAtOnce(true)), "", "a try to start the source once more")
        T_EndCopy(first)
        Check(InStr(said := T_Said(() => LeaveAtOnce(true)), AdminText(2)), "no try when the source has ended: " said)
    } finally {
        if (held)
            held.Close()
        try RegDeleteKey(T_KEY())
    }

    FirstOneIsDone() {
        first := T_Copy(pair.normal, pair.normal)
        FileDelete(pair.place "\source.txt")        ; it has left (Leaving)
        held.Close(), held := 0
    }
}
Test_BothLocksOrNone() {
    ; A normal copy holds the person's lock, perhaps with a question open. While this one waits for it, its own lock is free again and again.
    pair := T_AsProtected("both or none"), persons := FileOpen(APP_DATA_DIR "\start.lock", "w -rwd"), since := A_TickCount, wasFree := false
    SetTimer(Look, 20)
    turns := TakeLocks(false)
    SetTimer(Look, 0)
    Check(wasFree, "the own lock was held for 10 seconds while this copy waited for the other one")
    Eq(T_IsFree(T_OwnLock(pair)) " " T_IsFree(APP_DATA_DIR "\start.lock"), "0 0", "both locks after that; another could take them")
    for turn in turns
        turn.Close()
    if (IsObject(persons))
        persons.Close()
    Eq(T_IsFree(APP_DATA_DIR "\start.lock"), 1, "the person's lock, given back")

    Look() {
        if (!IsObject(persons))
            return
        if (!wasFree && T_IsFree(T_OwnLock(pair)))
            wasFree := true
        if (wasFree || A_TickCount - since > 10000)
            persons.Close(), persons := 0
    }
}
Test_NoClickIsAwaitedWithALock() {
    pair := T_AsProtected("no click"), seen := "", old := T_Copy(pair.normal, pair.normal)
    T_SetProp(old.stub, "HandOver.v1", 4711)        ; it never answers, so after ten seconds the question comes
    free() => T_IsFree(T_OwnLock(pair)) " " T_IsFree(APP_DATA_DIR "\start.lock")
    try {
        SetTimer(Answer, 50)
        ReplaceRunningCopy()
        Eq(seen, "1 1", "own lock and the person's free while 'Keep waiting?' is open")
        Eq(free(), "0 1", "the same once the other copy has answered")
        seen := ""
        ShowAdminText(2, 5)
        Eq(seen, "1 1", "the same while a message is open")
    } finally {
        SetTimer(Answer, 0)
    }

    Answer() {
        if (!(box := WinExist("minimize-to-tray ahk_class #32770 ahk_pid " ProcessExist())) || seen != "")
            return
        seen := free()
        T_SetProp(old.stub, "GivenTo", A_ScriptHwnd)
        asks := DllCall("GetDlgItem", "Ptr", box, "Int", 6, "Ptr")         ; IDYES
        PostMessage(asks ? 0x0111 : 0x0010, asks ? 6 : 0, 0, , box)        ; WM_COMMAND, WM_CLOSE
    }
}
Test_EndBeforeTheStubWindow() {
    ; Every end of a protected copy is Cleanup() from its first lock on, so also before the window for its icons is there.
    global scriptGuiHwnd
    pair := T_AsProtected("100% early"), stub := scriptGuiHwnd
    try {
        T_Setting(0), TakeLocks(false, true)
        scriptGuiHwnd := 0
        T_Exit("Close")
        Check(!FileExist(pair.place "\source.txt"), "it has not left")
        Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "        OnExit(Cleanup), TakeLocks(StartedByVelopack(), true)"), "nobody calls Cleanup() at such an end")
    } finally {
        scriptGuiHwnd := stub
        try RegDeleteKey(T_KEY())
    }
}
T_ChangingTask(looks) {
    ; A made-up task. Each look at its result gets the next one of looks, and so does each look at its state; "error" cannot be read.
    task := { results: 0, states: 0 }
    task.DefineProp("LastTaskResult", { get: (me) => Say(looks[Min(me.results += 1, looks.Length)][1]) })
    task.DefineProp("State", { get: (me) => Say(looks[Min(me.states += 1, looks.Length)][2]) })
    return task

    Say(value) {
        if (value == "error")
            throw OSError(2)
        return value
    }
}
Test_ResultsOfAStart() {
    ; Windows gives the number signed or not.
    for row in [[0x41303, 3, 0], [0x41301, 3, 0], [0x41325, 3, 0], [0x41301, 4, 0], [0x41325, 2, 0], [0, 3, 1], [7, 3, 1], [0x41306, 3, 1], [0x8004131F, 3, 1], [0x80070002, 3, 1], [-1073741819, 3, 1]]
        Eq(HasEnded({ LastTaskResult: row[1], State: row[2] }, &result) " " result, row[3] " " (row[1] & 0xFFFFFFFF), "ended, and the result " Format("0x{:X}", row[1] & 0xFFFFFFFF) " in state " row[2])

    ; What Windows says of a task can change from look to look. A 0 is looked at twice, and its state, too; another number once.
    for row in [["its own number", [[7, 3], [0, 3]], "ended 0x7, 1 1"]
        , ["0, then its own number", [[0, 3], [0x8007007E, 3]], "ended 0x8007007E, 2 2"]
        , ["0 twice", [[0, 3], [0, 3]], "ended 0x0, 2 2"]
        , ["0, then that it runs", [[0, 3], [0x41301, 4]], "not ended 0x41301, 2 2"]
        , ["0, then that it runs, still with 0", [[0, 3], [0, 4]], "not ended 0x0, 2 2"]
        , ["0, then that it waits in the queue, still with 0", [[0, 3], [0, 2]], "not ended 0x0, 2 2"]
        , ["0, then that it has not run", [[0, 3], [0x41303, 3]], "not ended 0x41303, 2 2"]
        , ["0, then a result that cannot be read", [[0, 3], ["error", 3]], "error 2, 2 1"]
        , ["0, then a state that cannot be read", [[0, 3], [0, "error"]], "error 2, 2 2"]] {
        task := T_ChangingTask(row[2]), result := 0
        try
            said := (HasEnded(task, &result) ? "ended " : "not ended ") Format("0x{:X}", result)
        catch OSError as e
            said := "error " e.Number
        Eq(said ", " task.results " " task.states, row[3], "answer, and the looks at result and state, for a task that says " row[1])
    }
    ; Without the time between them the second look would say the same as the first.
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "(Sleep(100), HasEnded(task, &result, true))"), "nothing waits before the second look")

    results := Map(0, 0, 3, 0, 1223, 0, -2147024770, 126, -2147216609, 0x8004131F, -1073741819, 0xC0000005, 0x41306, 0x41306)
    for code, wanted in results
        Eq(ErrorOfResult(code & 0xFFFFFFFF), wanted, "answer for the result " Format("0x{:X}", code & 0xFFFFFFFF))
    Check(InStr(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), "                code := ErrorOfResult(result)"), "a start does not answer with that")

    ; Real programs, whose own code stands for what Windows would say. First one whose end is awaited, then a start by the app: it may see the
    ; program while it still runs, and rightly says 0 then.
    whose.sid := UserSid(), name := "minimize-to-tray-test-" whose.sid, own := (*) => "", ends := 0
    told() {
        ends++
    }
    try {
        for code, wanted in results {
            what := Format("0x{:X}", code & 0xFFFFFFFF), result := 0
            RegisterTask(name, NormalTask(whose.sid, A_ComSpec, "/d /c exit " code), whose.sid, 3, "")
            task := TaskService().GetFolder("\").GetTask(name), task.Run(ComValue(1, 0))
            if (T_Wait(() => HasEnded(task, &result), "the end of a program that ends with " what))
                Eq(ErrorOfResult(result), wanted, "answer for what Windows says of a program that has ended with " what)
            answer := StartNormal("test", A_ComSpec, "/d /c exit " code, own)
            Check(answer == 0 || answer == wanted, "answer of a start that ends with " what ": " answer)
        }
        Eq(StartNormal("test", A_ComSpec, "/d /c exit -1073741819", own, told), 0, "the same, when only its end is awaited")
        T_Wait(() => ends, "the end of a program that has crashed")
        Eq(TaskIsThere(name), 0, "its task")
    } finally {
        DeleteTask(name)
    }
    for code in [0x8004131F, 0x41306, 0xA0001234]       ; the last one has no text of Windows
        Check(RegExMatch(AdminText(2, code), "Windows says: \S"), "nothing is said for " Format("0x{:X}", code) ": " AdminText(2, code))
}
T_IsInTheTaskRoot(kind, name) {
    ; By the list that Windows gives of its first task folder. An error is no "not there": it is thrown.
    root := TaskService().GetFolder("\"), list := (kind == "folder") ? root.GetFolders(0) : root.GetTasks(1)       ; TASK_ENUM_HIDDEN
    for item in list
        if (item.Name = name)
            return 1
    return 0
}
Test_DeletionThatFailsIsLogged() {
    ; Windows takes no task of this name, so each step fails, the deletion at the end, too.
    whose.sid := T_Sid(), code := 0, name := OneShotName(T_NameWindowsRefuses()), leadsTo := RegExReplace(name, "^.*\\"), folder := RegExReplace(name, "\\.*$")
    if (T_IsInTheTaskRoot("folder", folder)) {      ; not of this row, so it stays; and afterwards nobody could say whose it is
        Check(false, "test setup: Windows has a task folder " folder " already")
        return
    }
    try {
        said := T_DiagLog(() => code := StartNormal(T_NameWindowsRefuses(), A_ComSpec, "/d /c exit", (*) => ""))
        Check(code, "the start of a task that cannot be made")
        Check(InStr(said, "TASK " name " could not be deleted: error "), "the log: " said)
    } finally {
        ; Should Windows have taken the name all the same: a task under it or where ".." leads, and the folder before the first "\".
        DeleteTask(name), DeleteTask(leadsTo)
        try TaskService().GetFolder("\").DeleteFolder(folder, 0)        ; only an empty one goes
    }
    ; A look for the refused name itself would say nothing: Windows answers it with an error. A task in the folder keeps the folder.
    Eq(T_IsInTheTaskRoot("task", leadsTo) " " T_IsInTheTaskRoot("folder", folder), "0 0", "left behind: a task " leadsTo ", a task folder " folder)
}
Test_WindowsOfAProgramThatOnlySaysSoAreOffered() {
    ; It has the protected copy's path as its title, a stub window, a number, and says that it hands over.
    pair := T_AsProtected("made up"), w := Victim("plain", 100, 100, "mtt marked by a stranger", "mtt of a copy in a third folder")
    liar := T_Copy(pair.protected, A_AhkPath), third := T_Copy(pair.programs "\portable\minimize-to-tray.exe", A_AhkPath)
    T_SetProp(liar.stub, "Rest.v1", 4711)
    Eq(RunningCopies(true).Length " " RunningCopies(false).Length, "0 0", "copies it takes for its own or a partner")
    T_HasHidden(liar, w[1]), T_SetProp(liar.stub, "GivenTo", A_ScriptHwnd)
    WinHide(w[2]), T_SetProp(third.stub, "HandOver.v1", 4712), T_SetProp(w[2], "Holder", 4712), T_SetProp(w[2], "Hidden", 20260102030405)
    T_NewStart()
    Eq(Tracked() "|" T_Offered(w), "0|1", "windows in the tray without a question, and those in the dialog")
    CloseRescue()

    ; A real one is known although its file has another name by now, as after an update.
    real := T_Copy(pair.protected, pair.protected)
    FileMove(pair.protected, pair.place "\old-1.exe")
    Eq(OtherCopyRuns(false), 1, "a protected copy whose file was renamed")
    T_EndCopy(real)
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
    ; The whole app as a program of its own, once in each theme. It is a copy that differs in three places. It reads
    ; its settings from a registry key of the tests, so the user's own stay as they are. "About" is opened right
    ; before it looks for hidden windows, as by a click in the tray menu, which is there by then. And its last line
    ; writes the theme it has to a file: that line runs when the start has come to its end.
    key := "HKEY_CURRENT_USER\Software\minimize-to-tray-test"
    folder := T_SANDBOX "\whole-start", app := folder "\app.ahk"
    code := StrReplace(FileRead(A_ScriptDir "\..\minimize-to-tray.ahk", "UTF-8"), '"\Software\bilbospocketses\minimize-to-tray"', '"\Software\minimize-to-tray-test"', , &places)
    code := StrReplace(code, "`n    RescueOrphanedWindows()", "`n    ShowAbout(), RescueOrphanedWindows()", , &looks)
    Eq(places " " looks, "1 1", "test setup: places with the name of the settings key, and with the look for hidden windows")
    if (places != 1 || looks != 1)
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
        Check(T_OnScreen(pid, "AutoHotkeyGUI", "About minimize-to-tray"), theme ": About is not there any more")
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
    ; While Initialize() runs, a click in the tray menu or a dialog already reaches functions that read the
    ; globals. A line that begins at the left margin stands outside every function.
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
    Check(found >= 74, "only " found " first values were found. There were 74 when this row was written: when one was removed, lower that number here")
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
    stateFile := HIDDEN_STATE_FILE, exitLog := RESCUE_LOG_FILE
    HIDDEN_STATE_FILE := T_SANDBOX "\no such folder\hidden.json"
    RESCUE_LOG_FILE := T_SANDBOX "\exit-writes.log"
    T_Exit()
    HIDDEN_STATE_FILE := stateFile, RESCUE_LOG_FILE := exitLog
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
Test_OwnIconIsNotRepairedWhileItIsElsewhere() {
    ; The looks between two heartbeats: soon after the start, and after a changed display or an unlocked session. While another copy has the
    ; tray, the app's own icon is away on purpose, and nothing is to be said or done about it. The last part is the control: the same look
    ; does bring back an icon that Windows has lost.
    global handOver, restCopy
    gone() => !DiagProbeIconExists(A_ScriptHwnd, DiagAhkUid)
    wasCritical := A_IsCritical
    look() {
        lines := T_DiagLog(() => DiagRecoverIfAbsent("test"))    ; made for a thread of its own: it leaves Critical on
        Critical(wasCritical)
        return lines
    }
    try {
        A_IconHidden := true
        for what in ["handing over", "the rest"] {
            handOver := (A_Index == 1) ? { to: 0, pid: 0, given: [], offered: [] } : 0
            restCopy := (A_Index == 2) ? { seen: "", notBefore: 0, handedOver: false, told: false } : 0
            Eq(TrayIsElsewhere() " " gone(), "1 1", "test setup: the tray is elsewhere and the own icon is away, " what)
            Eq(look(), "", "log of a look while the tray is elsewhere, " what)
            Eq(A_IconHidden " " gone(), "1 1", "the own icon after that: hidden, not there, " what)
        }
        handOver := 0, restCopy := 0
        A_IconHidden := false
        Eq(gone(), 0, "test setup: the own icon is there again")
        Eq(look(), "", "log of a look at an icon that is there")
        nid := BuildNid(DiagAhkUid, 0)
        NumPut("Ptr", A_ScriptHwnd, nid, 8)         ; the app's own icon belongs to the main window, not to the stub window
        DllCall("shell32\Shell_NotifyIconW", "UInt", NIM_DELETE, "Ptr", nid, "Int")
        Eq(gone(), 1, "test setup: Windows has lost the icon")
        said := look()
        Check(InStr(said, "PROACTIVE-RECOVER (test)") && InStr(said, "proactive result: ahkIcon=present"), "log of a look at an icon that Windows has lost: <" said ">")
        Eq(gone(), 0, "the own icon is still not there after that look")
    } finally {
        handOver := 0, restCopy := 0
        Critical(wasCritical)
        if (A_IconHidden)
            A_IconHidden := false
    }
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
    cappedLog := DIAG_LOG_FILE, folder := T_SANDBOX "\j.logan"
    DirCreate(folder)
    DIAG_LOG_FILE := folder "\tray-diag.log"
    try {
        FileAppend(T_Repeat(Format("{:1000}", "x") "`n", 1100), DIAG_LOG_FILE, "UTF-8")
        DiagLog("after the cap")
        Check(FileGetSize(DIAG_LOG_FILE) < 1000, "log not rotated: " FileGetSize(DIAG_LOG_FILE) " bytes")
        Check(FileExist(folder "\tray-diag.prev.log"), "previous log not kept")
    } finally {
        DIAG_LOG_FILE := cappedLog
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
    isGray := !ctrl.Enabled, wanted := isGray ? 3 : 4.5         ; a gray label has a contrast of 6.3 at the most, the usual one 14.7
    focused := "test setup: " what ": it has the focus, whose rectangle would count as letters", hasFocus := ctrl.Focused
    if (hasFocus)
        return Check(false, focused)
    rect := Buffer(16, 0), DllCall("GetWindowRect", "Ptr", ctrl.Hwnd, "Ptr", rect)
    x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int"), w := NumGet(rect, 8, "Int") - x, h := NumGet(rect, 12, "Int") - y
    for place in [0.05, 0.3, 0.5, 0.7, 0.95] {
        over := DllCall("WindowFromPoint", "Int64", Integer(y + h // 2) << 32 | Integer(x + w * place) & 0xFFFFFFFF, "Ptr")
        if (over != ctrl.Hwnd && !(isGray && over == ctrl.Gui.Hwnd))     ; Windows can pass over a disabled control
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
        label += (ratio >= 1.1), clear += (ratio >= wanted), best := Max(best, ratio)
        if (theme = "dark" && ratio >= 1.1 && T_Contrast(color, 0) < T_Contrast(back, 0)) {     ; darker. Black has 1.27 here
            dark += 1, black := Max(black, ratio)
            if (dark <= 20)
                places .= Format(" | {},{} {:06X}", Mod(i - 1, w), (i - 1) // w, color)
        }
    }
    Check(isGray || box >= ENOUGH, what ": no box is drawn, " box " pixels")        ; Windows' own box of a disabled one can be too faint to count
    if (label < ENOUGH)
        return Check(false, what ": no label is drawn, " label " pixels")
    if (clear < ENOUGH)
        return Check(false, what ": the label cannot be read: contrast " Round(best, 1) " to its background, " wanted " is wanted (" clear " of " label " pixels have it)")
    ; A light label that lies just over the black one of Windows leaves no pixel darker than the background; one pixel beside it, dozens.
    Check(!dark, what ": the black label of Windows shows beside the light one: " dark " pixels are darker than the background, contrast up to " Round(black, 2) places)
    Check(!isGray || best < 10, what ": the label looks like one that can be changed: contrast " Round(best, 1))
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
        for enabled in [0, 1]       ; as while a protected copy is awaited, and after that (UpdateRunAsAdminUI)
            aboutRunAsAdminCb.Enabled := enabled, T_LooksAtCheckbox(aboutRunAsAdminCb, "dark", enabled ? "last" : "grayed-out")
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
Test_NoUpdateCheckOnWindows10() {
    for build, expected in Map(17763, "", 19045, "", 21999, "", 22000, "check", 26100, "check") {
        asked := ""
        CheckForUpdateAsync(build, true, (command, *) => asked .= command)
        Eq(asked, expected, "what the helper is asked on build " build)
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
    folder := T_SANDBOX "\start\bilbospocketses\minimize-to-tray", startLog := folder "\tray-diag.log", answerFile := folder "\update-apply.txt"
    EnvSet("LOCALAPPDATA", T_SANDBOX "\start")
    EnvSet("MTT_TEST_OUT", T_SANDBOX "\suspended.txt")
    try {
        for row in [["", 0, ""], ["/updatefailed", 1, ""], ["/updatefailed", 1, "no downloaded`r`nrelease to apply"]] {
            args := row[1], expected := row[2]
            try FileDelete(startLog)
            if (row[3] != "") {
                DirCreate(folder)
                FileAppend("error`n`n" row[3], answerFile, "UTF-8-RAW")
            }
            T_RunToEnd(Format('"{1}" /ErrorStdOut "{2}\start.ahk" {3}', A_AhkPath, A_ScriptDir, args))
            said := FileExist(startLog) ? FileRead(startLog, "UTF-8") : ""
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
