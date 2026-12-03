; 长文本聊天复现：测量写入 claude 时界面线程被阻塞多久、回复是否正常
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk

global OUTF := A_ScriptDir "\longtest_result.txt"
try FileDelete(OUTF)
W(s) => FileAppend(FormatTime(, "HH:mm:ss") "  " s "`n", OUTF, "UTF-8")

dataDir := EnvGet("LOCALAPPDATA") "\quickAI"
ClaudeSession.workDir := dataDir "\work"
cfg := AppConfig(A_ScriptDir "\..\actions.ini")
global claude := DetectClaude(cfg.claudePathSetting), args := Trim(cfg.extraArgs), chat := cfg.actions[2]
long := FileRead(A_ScriptDir "\samples\long_en.txt", "UTF-8")
global cases := [["4.8k 字", long], ["19k 字", long long long long]]
global idx := 0
WarmPool.Configure(true, "c", () => ClaudeSession(claude, args))
W("预热 10 秒…")
SetTimer(Next, -10000)

; 心跳：界面线程被阻塞时，心跳间隔会变大
global lastBeat := A_TickCount, maxGap := 0
SetTimer(Beat, 50)
Beat() {
    global lastBeat, maxGap
    gap := A_TickCount - lastBeat
    if (gap > maxGap)
        maxGap := gap
    lastBeat := A_TickCount
}

Next() {
    global idx, cases, t0, first, maxGap
    idx++
    if (idx > cases.Length) {
        W("DONE"), WarmPool.Shutdown()
        ExitApp
    }
    name := cases[idx][1], text := cases[idx][2]
    msg := FillTemplate(chat.prompt, Map("text", text, "input", "用三句话概括这段内容。"))
    s := WarmPool.Take("c", () => ClaudeSession(claude, args))
    first := 0, maxGap := 0
    t0 := A_TickCount
    s.Ask(msg, 120, (d) => (first ? 0 : first := A_TickCount - t0), (r) => Done(name, r, s))
    W(name "：消息 " StrLen(msg) " 字符，Ask() 返回用时 " (A_TickCount - t0) " ms（这段时间界面是卡住的）")
}
Done(name, r, s) {
    global t0, first, maxGap
    W(name "：ok=" r.ok "  首字 " Round(first / 1000, 1) "s  完成 " Round((A_TickCount - t0) / 1000, 1) "s  界面最长停顿 " maxGap " ms")
    W("   " (r.ok ? SubStr(StrReplace(r.text, "`n", " "), 1, 90) : SubStr(StrReplace(r.error, "`n", " "), 1, 200)))
    s.Close()
    SetTimer(Next, -10000)
}
