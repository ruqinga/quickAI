; 用真实的 Claude / Codex 验证窗口内切换模型（会消耗少量额度）。结果写入 realswitchtest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk

TestStart(A_ScriptDir "\realswitchtest_result.txt", "用真实的 Claude / Codex 换模型（消耗少量额度）")
OnError(TestCrash)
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
action := {title: "quickAI 测试", busyText: "…", prompt: "", args: "", type: "chat"}

global lastReply := ""
Ask(win, text) {
    n := win.memory.turns.Length
    win.wv.ExecuteScriptAsync("input.value='" text "';send()").await()
    end := A_TickCount + 90000
    while (win.memory.turns.Length = n && A_TickCount < end) {
        if InStr(win.wv.ExecuteScriptAsync("document.querySelector('.error')?.textContent || ''").await(), " ")
            break
        Sleep(200)
    }
    global lastReply
    reply := win.memory.turns.Length > n ? win.memory.turns[-1].reply
        : "FAILED " win.wv.ExecuteScriptAsync("document.querySelector('.error')?.textContent || 'no reply'").await()
    lastReply := reply
    W("   " win.EngineName() " 返回：" SubStr(StrReplace(reply, "`n", " "), 1, 200))
}
Main() {
    c := WebChatWindow(StubApp(cfg), action, "", 200, 100)
    while !(c.ready && c.wv)
        Sleep(50)
    Sleep(500)
    Section("真实模型之间切换", "换模型后仍记得第一问里的暗号 PELICAN", c)
    Ask(c, "【quickAI测试】请记住暗号 PELICAN，只回复 OK。")
    Check("Claude 默认模型记暗号", "回复 OK", InStr(lastReply, "OK"))
    c.SwitchEngine("claude|haiku")
    Ask(c, "【quickAI测试】暗号是什么？只回复暗号。")
    Check("换到 Claude Haiku", "回复 PELICAN", InStr(lastReply, "PELICAN"))
    codex := WebAiWindow.CodexModels()
    c.SwitchEngine("codex|" codex[codex.Length][1])
    Ask(c, "【quickAI测试】再说一遍暗号，只回复暗号。")
    Check("换到 Codex", "回复 PELICAN", InStr(lastReply, "PELICAN"))
    c.Close()
    TestEnd()
}
SetTimer(Main, -200)
