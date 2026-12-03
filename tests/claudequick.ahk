; 真实 Claude 冒烟测试：一句话，验证启动（作业对象）与结束后进程是否清理干净
#Requires AutoHotkey v2.0
#Include ..\lib\Json.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
global out := A_ScriptDir "\claudequick_result.txt"
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
ClaudeSession.workDir := A_Temp
path := DetectClaude("")
W("claude=" path)
global s := ClaudeSession(path, '--tools "" --safe-mode --model sonnet')
t0 := A_TickCount
s.Ask("只回答两个字母：OK", 90, (*) => 0, Done)
Done(r) {
    W("ok=" r.ok " text=" r.text " err=" r.error " ms=" (A_TickCount - t0))
    pid := s.pid
    s.Close()
    SetTimer(() => (W("process alive after Close=" (ProcessExist(pid) ? 1 : 0)), ExitApp()), -800)
}
SetTimer(() => (W("TIMEOUT"), ExitApp()), -100000)
