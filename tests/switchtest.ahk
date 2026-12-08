; 窗口内切换引擎自测（真实窗口 + 本地假引擎，不调用任何 AI 服务）。
; 先运行 python tests\api_mock.py 18765，再运行本脚本；结果写入 switchtest_result.txt，窗口截图 switchtest_*.png
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk

global out := A_ScriptDir "\switchtest_result.txt", fails := 0
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
Check(name, ok) {
    global fails
    fails += ok ? 0 : 1
    W((ok ? "PASS " : "FAIL ") name)
}
OnError((e, m) => (W("ERR " e.Message " " e.Extra " line " e.Line), ExitApp(1), 1))
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -120000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(data "\tmp")
TurnSession.tmpDir := data "\tmp", ScreenSnip.tmpDir := data "\tmp", ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"

py := FindOnPath("python")
ini := data "\tmp\switchtest.ini"
try FileDelete(ini)
FileAppend("[General]`nProvider=api:MockA`nTimeoutSec=30`n"
    . "[Agent.Fake]`nCommand=`"" py "`" `"" A_ScriptDir "\fake_agent.py`"`n"
    . "[Api.MockA]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`nVision=0`n"
    . "[Api.MockB]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=b`nVision=1`n"
    . "[Api.Bad]`nBaseUrl=http://127.0.0.1:18765`nApiKey=wrong`nModel=x`nVision=0`n", ini, "UTF-8")

; 与 QuickAIApp 里窗口用到的部分一致；会话记录在 sessions 里供检查
class StubApp {
    __New(cfg) {
        this.cfg := cfg, this.sessions := []
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["api:MockA", "api:MockB", "agent:Fake", "api:Bad", "agent:Nope"]
    EngineProblem(id) => this.cfg.Engine(id) ? "" : "没有这个引擎"
    ArgsFor(a) => Trim(this.cfg.extraArgs " " a.args)
    ListModels(e, done) => ApiSession.ListModels(e, done)
    NewSession(a, id := "") {
        e := this.cfg.Engine(this.cfg.provider)
        s := e.kind = "api" ? ApiSession(e) : CliAgentSession(e)
        this.sessions.Push(s)
        return s
    }
}
app := StubApp(AppConfig(ini))
action := {title: "Chat with AI", busyText: "思考中…", prompt: "", imagePrompt: "", args: "", type: "chat"
    , sourceLabel: "原文", resultLabel: "结果", copyLabel: "复制"}

WaitFor(fn, secs := 30) {
    end := A_TickCount + secs * 1000
    while (A_TickCount < end) {
        if fn()
            return true
        Sleep(50)
    }
    return false
}
Js(win, code) => win.wv.ExecuteScriptAsync(code).await()
Say(win, text) => Js(win, "input.value='" text "';send()")
Pick(win, id) {
    WaitFor(() => Js(win, "!!document.getElementById('engine')") = "true")   ; 菜单可能还没画出来
    if !InStr(id, "|")   ; 只给提供商：取该组第一个模型
        id := StrReplace(Js(win, "[...engine.options].find(o=>o.value.startsWith('" id "|')).value"), "`"")
    Js(win, "engine.value='" id "';engine.onchange()")
}
Regen(win) => Js(win, "document.querySelector('.regen').click()")
Count(win, selector) => Integer(Js(win, "document.querySelectorAll('" selector "').length"))
Shot(win, name) {
    Sleep(500)
    WinGetPos(&x, &y, &w, &h, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, w, h)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
    bin := Buffer(n)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
    f := FileOpen(A_ScriptDir "\switchtest_" name ".png", "w"), f.RawWrite(bin), f.Close()
}
Main() {
    ; ---- 聊天窗口 ----
    c := WebChatWindow(app, action, "", 200, 100)
    Check("chat ready", WaitFor(() => c.ready && c.wv))
    Sleep(500)
    Check("menu lists usable engines only", Js(c, "[...engine.querySelectorAll('optgroup')].map(g=>g.label).join()") = '"MockA,MockB,Fake,Bad"')
    Check("api models fetched into menu", WaitFor(() => Js(c, "[...engine.options].some(o=>o.value==='api:MockA|m2-vision')") = "true", 10))
    Check("current item shows provider and model", Js(c, "engine.selectedOptions[0].textContent") = '"MockA · a"')
    Say(c, "QUESTION-ONE")
    Check("turn 1", WaitFor(() => c.memory.turns.Length = 1))
    Pick(c, "agent:Fake")
    Check("switched to agent", WaitFor(() => c.app.cfg.provider = "agent:Fake"))
    Check("default engine unchanged", app.cfg.provider = "api:MockA")
    Say(c, "QUESTION-TWO")
    Check("busy: menu disabled", Js(c, "engine.disabled") = "true")
    c.SwitchEngine("api:MockB")
    Check("busy: switch refused", c.app.cfg.provider = "agent:Fake")
    Check("turn 2", WaitFor(() => c.memory.turns.Length = 2))
    sent := c.sess.turns[1][1]
    Check("agent got history + new question", InStr(sent, "QUESTION-ONE") && InStr(sent, "第1轮") && InStr(sent, "QUESTION-TWO"))
    Check("memory keeps the plain question", c.memory.turns[2].ask = "QUESTION-TWO")
    Say(c, "QUESTION-THREE")
    Check("turn 3", WaitFor(() => c.memory.turns.Length = 3))
    Check("history not resent on same engine", !InStr(c.sess.turns[2][1], "对话记录"))
    Pick(c, "api:MockB")
    WaitFor(() => c.app.cfg.provider = "api:MockB")
    Say(c, "QUESTION-FOUR")
    Check("turn 4", WaitFor(() => c.memory.turns.Length = 4))
    sent := c.sess.history[2]["content"]
    Check("api got all earlier turns", InStr(sent, "QUESTION-ONE") && InStr(sent, "QUESTION-TWO") && InStr(sent, "QUESTION-THREE") && InStr(sent, "QUESTION-FOUR"))
    Check("model menu sits in the composer", Js(c, "!!engine.closest('.composer')") = "true")
    Check("one regenerate button", Count(c, ".regen") = 1)
    Pick(c, "agent:Fake")
    WaitFor(() => c.app.cfg.provider = "agent:Fake")
    Regen(c)
    Check("regenerate with another model", WaitFor(() => !c.busy && c.memory.turns.Length = 4 && InStr(c.memory.turns[4].reply, "第二段")))
    Sleep(300)
    sent := c.sess.turns[1][1]
    Check("regenerate resends same question once", InStr(sent, "QUESTION-THREE") && StrSplit(sent, "QUESTION-FOUR").Length = 2)
    Check("old answer replaced", Count(c, ".answer") = 4 && Count(c, ".regen") = 1)
    Pick(c, "api:Bad")
    WaitFor(() => c.app.cfg.provider = "api:Bad")
    kept := c.memory.turns[4].reply
    Regen(c)
    Check("failed regenerate finishes", WaitFor(() => Count(c, ".regen-error") = 1 && !c.busy))
    Sleep(300)
    Check("failed regenerate keeps old answer", c.memory.turns.Length = 4 && c.memory.turns[4].reply = kept && Count(c, ".answer:not([hidden])") = 4 && Count(c, ".regen-error") = 1)
    Pick(c, "api:MockB")
    WaitFor(() => c.app.cfg.provider = "api:MockB")
    Say(c, "QUESTION-FIVE")
    Check("chat continues after failure", WaitFor(() => c.memory.turns.Length = 5))
    Sleep(300)
    Check("history intact", InStr(c.sess.history[2]["content"], "QUESTION-FOUR"))
    Check("regenerate moved to newest answer", Count(c, ".regen") = 1 && Count(c, ".regen-error") = 0)
    Shot(c, "chat")
    c.Close()

    ; ---- 历史里的截图：能看图的收原图，不能看图的换成文字 ----
    m := ChatMemory()
    img := Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", "AAAA"))
    m.Add([img, Map("type", "text", "text", "看图")], "好的")
    m.Switched()
    v := m.Wrap("继续", true), t := m.Wrap("继续", false)
    Check("vision engine gets the image", v is Array && v.Length = 3 && v[2]["type"] = "image")
    Check("text engine gets a placeholder", t is String && InStr(t, "截图") && InStr(t, "继续"))

    ; ---- 模型选择只改本窗口 ----
    x := WebResultWindow(app, action, "X", 200, 100)
    WaitFor(() => x.ready && x.wv && !x.sess)
    x.SetModel("api:MockA", "m2-vision")
    Check("api model changed in window only", x.app.cfg.Engine("api:MockA").model = "m2-vision" && app.cfg.Engine("api:MockA").model = "a")
    x.action := {args: "--model haiku", title: ""}
    x.SetModel("claude", "opus")
    Check("claude model overrides module args", x.ModelOf("claude") = "opus" && !InStr(x.app.cfg.extraArgs, "sonnet") && InStr(app.cfg.extraArgs, "sonnet"))
    x.SetModel("codex", "gpt-test")
    Check("codex model in window only", x.ModelOf("codex") = "gpt-test" && app.cfg.codexModel = "")
    t0 := A_TickCount
    found := WebAiWindow.CodexModels()
    names := ""
    for f in found
        names .= f[1] " "
    W("codex models: " found.Length " read in " (A_TickCount - t0) " ms: " names)
    x.Close()

    ; ---- 结果窗口：切换即重新生成 ----
    r := WebResultWindow(app, action, "SOURCE-TEXT", 200, 100)
    Check("result ready", WaitFor(() => r.ready && r.wv && !r.sess))
    n := r.app.sessions.Length
    Pick(r, "agent:Fake")
    Check("result regenerates on switch", WaitFor(() => r.app.sessions.Length = n + 1 && !r.sess))
    Check("result shows agent output", InStr(Js(r, "document.getElementById('result').textContent"), "第二段"))
    Shot(r, "result")
    r.Close()

    ; ---- 翻译窗口 ----
    tr := {title: "翻译", busyText: "翻译中…", prompt: "RULES-MARK", imagePrompt: "", args: "", type: "translate"}
    t := WebTranslateWindow(app, tr, "SELECTED", 200, 100)
    Check("translate first turn", WaitFor(() => t.ready && t.memory.turns.Length = 1))
    Pick(t, "agent:Fake")
    WaitFor(() => t.app.cfg.provider = "agent:Fake")
    Say(t, "SECOND-LINE")
    Check("translate second turn", WaitFor(() => t.memory.turns.Length = 2))
    sent := t.sess.turns[1][1]
    Check("rules and history carried over", InStr(sent, "RULES-MARK") && InStr(sent, "SELECTED") && InStr(sent, "SECOND-LINE"))
    Check("menu enabled after reply", WaitFor(() => Js(t, "engine.disabled") = "false", 5))
    n := t.app.sessions.Length
    Regen(t)
    Check("translate regenerate", WaitFor(() => t.app.sessions.Length > n && !t.busy && Count(t, ".regen") = 1 && !Count(t, "[hidden]")))
    Check("translate keeps one copy per line", Count(t, ".turn") = 2 && Count(t, ".tr") = 2 && t.memory.turns.Length = 2)
    Pick(t, "api:Bad")
    WaitFor(() => t.app.cfg.provider = "api:Bad")
    Regen(t)
    Check("translate failed regenerate finishes", WaitFor(() => Count(t, ".regen-error") = 1 && !t.busy))
    Check("translate failed regenerate restores", t.memory.turns.Length = 2 && Count(t, ".tr") = 2 && Count(t, ".regen") = 1)
    Shot(t, "translate")
    t.Close()

    W("failures: " fails)
    ExitApp(fails ? 1 : 0)
}
SetTimer(Main, -200)
