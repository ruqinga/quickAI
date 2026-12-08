; 用真实的 Claude / Codex 验证窗口内切换模型（会消耗少量额度）。结果写入 realswitchtest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk

global out := A_ScriptDir "\realswitchtest_result.txt"
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
OnError((e, m) => (W("ERR " e.Message " line " e.Line), ExitApp(1), 1))
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -240000)
OnExit((*) => WarmPool.Shutdown())

data := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(data "\work")
ClaudeSession.workDir := data "\work"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"

class StubApp {
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["claude", "codex"]
    EngineProblem(id) => ""
    ArgsFor(a) => Trim(this.cfg.extraArgs " " a.args)
    ListModels(e, done) => 0
    NewSession(a, id := "") => this.cfg.provider = "codex"
        ? CodexSession(DetectCodex(this.cfg.codexPathSetting), this.cfg.codexModel, id)
        : ClaudeSession(DetectClaude(this.cfg.claudePathSetting), this.ArgsFor(a) (id != "" ? " --resume " id : ""))
}
cfg := AppConfig(A_ScriptDir "\..\actions.example.ini")
cfg.provider := "claude"
action := {title: "test", busyText: "…", prompt: "", args: "", type: "chat"}

Ask(win, text) {
    n := win.memory.turns.Length
    win.wv.ExecuteScriptAsync("input.value='" text "';send()").await()
    end := A_TickCount + 90000
    while (win.memory.turns.Length = n && A_TickCount < end) {
        if InStr(win.wv.ExecuteScriptAsync("document.querySelector('.error')?.textContent || ''").await(), " ")
            break
        Sleep(200)
    }
    reply := win.memory.turns.Length > n ? win.memory.turns[-1].reply
        : "FAILED " win.wv.ExecuteScriptAsync("document.querySelector('.error')?.textContent || 'no reply'").await()
    W(win.EngineName() " → " SubStr(StrReplace(reply, "`n", " "), 1, 200))
}
Main() {
    c := WebChatWindow(StubApp(cfg), action, "", 200, 100)
    while !(c.ready && c.wv)
        Sleep(50)
    Sleep(500)
    Ask(c, "Remember the code word PELICAN. Reply with OK only.")
    c.SwitchEngine("claude|haiku")
    Ask(c, "What was the code word? Reply with the word only.")
    codex := WebAiWindow.CodexModels()
    c.SwitchEngine("codex|" codex[codex.Length][1])
    Ask(c, "Say the code word again, one word only.")
    c.Close()
    ExitApp()
}
SetTimer(Main, -200)
