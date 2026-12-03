#Requires AutoHotkey v2.0
#SingleInstance Force
#Include ..\lib\Json.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\CodexSession.ahk
Persistent
global logfile := A_ScriptDir "\codextest_result.txt"
try FileDelete(logfile)
Log(s) => FileAppend(s Chr(10), logfile, "UTF-8")
OnError((e, *) => (Log("ERROR " e.Message " line " e.Line), ExitApp(1)))
global work := EnvGet("LOCALAPPDATA") "\quickAI\work"
DirCreate(work)
ClaudeSession.workDir := work
ClaudeJob.tmpDir := A_Temp
global codex := DetectCodex(EnvGet("QUICKAI_CODEX"))   ; 留空 = 自动检测
if (codex = "") {
    Log("SKIP codex not found (set QUICKAI_CODEX or add codex to PATH)")
    ExitApp(0)
}
global s := CodexSession(codex)
global deltas := 0, phase := 1, savedThread := ""
OnExit((*) => ClaudeSession.CloseAll())
SetTimer((*) => (Log("FAIL watchdog"), ExitApp(2)), -150000)
s.Ask("Remember the code word ORBIT-739. Reply with that word and a short greeting in Chinese.", 60,
    d => Delta(d), r => Done(r))
Delta(d) {
    global deltas
    deltas++
    Log("DELTA " d)
}
Done(r) {
    global phase, savedThread, s, deltas
    Log("PHASE " phase " ok=" r.ok " deltas=" deltas " text=" r.text " error=" r.error)
    if !r.ok || deltas = 0
        ExitApp(3)
    if (phase = 1) {
        savedThread := r.sessionId, phase := 2, deltas := 0
        SetTimer((*) => s.Ask("What code word did I ask you to remember? Reply with only the code word.", 60,
            d => Delta(d), r => Done(r)), -50)
    } else if (phase = 2) {
        if !InStr(r.text, "ORBIT-739")
            ExitApp(4)
        s.Close()
        s := CodexSession(codex, "", savedThread)
        phase := 3, deltas := 0
        SetTimer((*) => s.Ask("Repeat our code word, only the word.", 60, d => Delta(d), r => Done(r)), -50)
    } else {
        if !InStr(r.text, "ORBIT-739")
            ExitApp(5)
        Log("PASS streaming, UTF-8, multi-turn, resume, cleanup")
        s.Close()
        ExitApp()
    }
}
