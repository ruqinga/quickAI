; 流式 + 预热自测：结果写入 tests\streamtest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk

global OUTF := A_ScriptDir "\streamtest_result.txt"
try FileDelete(OUTF)
W(s) => FileAppend(s "`n", OUTF, "UTF-8")

dataDir := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(dataDir "\work"), DirCreate(dataDir "\tmp")
ClaudeSession.workDir := dataDir "\work"
cfg := AppConfig(A_ScriptDir "\..\actions.ini")
global claude := DetectClaude(cfg.claudePathSetting), args := Trim(cfg.extraArgs)
global tr := cfg.actions[1]
email := FileRead(A_ScriptDir "\samples\email_en.txt", "UTF-8")
global prompt := FillTemplate(tr.prompt, Map("text", email))

WarmPool.Configure(true, "c", () => ClaudeSession(claude, args))
W("预热 10 秒…")
SetTimer(Test1, -10000)

Test1() {
    global t0 := A_TickCount, first := 0, chunks := 0
    s := WarmPool.Take("c", () => ClaudeSession(claude, args))
    W("1) 预热进程翻译  pid=" s.pid)
    s.Ask("[任务编号 " A_TickCount "，忽略此编号] " prompt, 120, OnD, (r) => (Done1(r), s.Close()))
}
OnD(d) {
    global first, chunks, t0
    chunks++
    if !first
        first := A_TickCount - t0
}
Done1(r) {
    global t0, first, chunks
    W("   首字 " Round(first / 1000, 1) "s  完成 " Round((A_TickCount - t0) / 1000, 1) "s  增量批次=" chunks "  ok=" r.ok)
    W("   " SubStr(StrReplace(r.text, "`n", " / "), 1, 80))
    SetTimer(Test2, -3000)
}

; 同一进程多轮对话
Test2() {
    global chat := WarmPool.Take("c", () => ClaudeSession(claude, args)), t0 := A_TickCount, first := 0, chunks := 0
    W("2) 聊天第 1 轮  pid=" chat.pid)
    chat.Ask("记住这个名字：Priya，负责 Project Falcon。只回复“好的”。", 120, OnD, Chat1)
}
Chat1(r) {
    global chat, t0, first, chunks
    W("   首字 " Round(first / 1000, 1) "s  完成 " Round((A_TickCount - t0) / 1000, 1) "s ok=" r.ok " → " r.text "  sid=" SubStr(r.sessionId, 1, 8))
    t0 := A_TickCount, first := 0
    W("   第 2 轮（同一进程，不重启）")
    chat.Ask("刚才那个项目的负责人是谁？只回答名字。", 120, OnD, Chat2)
}
Chat2(r) {
    global chat, t0, first
    W("   首字 " Round(first / 1000, 1) "s  完成 " Round((A_TickCount - t0) / 1000, 1) "s ok=" r.ok " → " r.text "  sid=" SubStr(r.sessionId, 1, 8))
    chat.Close()
    Test3()
}

; 关闭预热：现开进程（对照）
Test3() {
    WarmPool.Configure(false, "c", () => ClaudeSession(claude, args))
    global t0 := A_TickCount, first := 0, chunks := 0
    s := WarmPool.Take("c", () => ClaudeSession(claude, args))
    W("3) 未预热（现开进程）")
    s.Ask("[任务编号 " A_TickCount "，忽略此编号] " prompt, 120, OnD, (r) => (Done3(r), s.Close()))
}
Done3(r) {
    global t0, first
    W("   首字 " Round(first / 1000, 1) "s  完成 " Round((A_TickCount - t0) / 1000, 1) "s ok=" r.ok)
    Test4()
}

; 错误：路径不存在
Test4() {
    s := ClaudeSession("C:\nope\claude.exe", args)
    s.Ask("hi", 10, OnD, (r) => (W("4) 路径错误 ok=" r.ok " → " SubStr(StrReplace(r.error, "`n", " "), 1, 60)), Test5()))
}
Test5() {
    W("5) 剩余进程数（应为 0）= " ClaudeSession.all.Count)
    WarmPool.Shutdown()
    W("DONE")
    ExitApp
}
