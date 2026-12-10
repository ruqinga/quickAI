; 超时、出错的一轮记入历史并续接。先运行 python tests\api_mock.py 18765；结果写入 failtest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
global DATA_DIR := EnvGet("LOCALAPPDATA") "\quickAI\tmp\testdata"
#Include ..\lib\DictData.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\Workspace.ahk
#Include ..\lib\Plugins.ahk

TestStart(A_ScriptDir "\failtest_result.txt", "超时、出错的一轮记入历史并续接（本地假引擎和假会话）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -120000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\failtest"
try DirDelete(box, true)
DirCreate(box)
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
PluginGate.file := box "\allowed.txt"

ini := box "\a.ini"
FileAppend("[General]`nProvider=api:Bad`nTimeoutSec=30`nAutoClassify=0`n"
    . "[Api.Mock]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`n"
    . "[Api.Bad]`nBaseUrl=http://127.0.0.1:18765`nApiKey=wrong`nModel=x`n", ini, "UTF-8")

; 假的可续接会话：第一次超时（带会话 id），之后成功
class FakeSession {
    static calls := []
    __New(id) {
        this.id := id
    }
    Alive() => true
    Close() => 0
    Ask(content, timeoutSec, onDelta, onDone) {
        FakeSession.calls.Push({id: this.id, content: content})
        r := FakeSession.calls.Length = 1
            ? {ok: false, text: "做了一半", sessionId: "sid-1", cwd: "C:\x", error: "调用超时（测试）"}
            : {ok: true, text: "做完了", sessionId: "sid-1", error: ""}
        SetTimer(() => onDone(r), -50)
    }
}
class StubApp {
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["claude", "api:Mock", "api:Bad"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    ShowSettings() => 0
    NewSession(a, id := "") => this.cfg.provider = "claude" ? FakeSession(id) : ApiSession(this.cfg.Engine(this.cfg.provider))
}
app := StubApp(AppConfig(ini))
app.cfg.actions := []
action := {title: "quickAI 测试", busyText: "…", prompt: "", imagePrompt: "", args: "", type: "chat"
    , sourceLabel: "原文", resultLabel: "结果", copyLabel: "复制"}

WaitFor(fn, secs := 20) {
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
Count(win, selector) => Integer(Js(win, "document.querySelectorAll('" selector "').length"))
Turns(id) => History.Load(id)["turns"]
Main() {
    c := WebChatWindow(app, action, "", 200, 100)
    WaitFor(() => c.ready && c.wv)
    Section("接口出错", "这一问记入历史，重试时替换", c)
    Say(c, "【quickAI测试】第1问")
    Check("出错", "显示错误和说明", WaitFor(() => Count(c, ".error") = 1 && !c.busy) && InStr(Js(c, "document.querySelector('.error').textContent"), "记入历史"))
    Check("历史记录", "有这一问和错误原因，没有续接命令", c.convId != "" && Turns(c.convId).Length = 1 && Turns(c.convId)[1]["user"] = "【quickAI测试】第1问" && Turns(c.convId)[1]["error"] != "" && Turns(c.convId)[1]["resume"] = "")
    c.SwitchEngine("api:Mock")
    Js(c, "document.querySelector('.regen').click()")
    Check("重试成功", "历史里替换掉失败的那一轮", WaitFor(() => !c.busy && Turns(c.convId).Length = 1 && !Turns(c.convId)[1].Has("error")))
    c.Close()

    app.cfg.provider := "claude"
    w := WebChatWindow(app, action, "", 200, 100)
    WaitFor(() => w.ready && w.wv)
    Section("超时后续接", "给出 resume 命令，发“继续”接原会话", w)
    Say(w, "【quickAI测试】长任务")
    Check("超时", "显示命令和复制按钮", WaitFor(() => Count(w, ".error") = 1 && !w.busy) && InStr(Js(w, "document.querySelector('.error').textContent"), "claude --resume sid-1") && Count(w, ".answer .tools button") >= 1)
    Check("历史记录", "保留已生成部分、会话 id、命令", Turns(w.convId)[1]["reply"] = "做了一半" && Turns(w.convId)[1]["session"] = "sid-1" && InStr(Turns(w.convId)[1]["resume"], "sid-1"))
    id := w.convId
    w.Close()

    app.cfg.provider := "claude"
    h := WorkspaceWindow.Open(app)
    WaitFor(() => h.ready && h.wv)
    h.Load(id)
    Section("从历史打开", "能看到失败的一轮，发“继续”接原会话", h)
    Check("历史里显示", "问题、错误和命令", WaitFor(() => Count(h, "#log .error") = 1) && InStr(Js(h, "document.querySelector('#log .error').textContent"), "sid-1"))
    Say(h, "继续")
    Check("继续", "收到回答", WaitFor(() => !h.busy && Turns(id).Length = 2))
    last := FakeSession.calls[-1]
    Check("续接方式", "resume 原会话，只发新消息", last.id = "sid-1" && last.content = "继续")
    h.Close()

    Section("会话 id", "真实会话对象在没做完时带回可续接的 id")
    s := ClaudeSession("", ""), s.deltaBuf := ""
    s._OnLine('{"type":"system","subtype":"init","session_id":"abc"}')
    got := {}
    s.busy := true, s.onDone := r => got.r := r
    s._Finish({ok: false, text: "", sessionId: "", error: "x"})
    Check("Claude", "取 init 里的 id", got.r.sessionId = "abc" && got.r.cwd != "")
    x := CodexSession("", "", "t-1"), x.deltaBuf := ""
    x.busy := true, x.onDone := r => got.r := r
    x._Finish({ok: false, text: "", sessionId: "t-1", error: "x"})
    Check("Codex 没接上", "不给 id", got.r.sessionId = "")
    x.ready := true, x.busy := true, x.onDone := r => got.r := r
    x._Finish({ok: false, text: "", sessionId: "", error: "x"})
    Check("Codex 已接上", "给线程 id", got.r.sessionId = "t-1")
    TestEnd()
}
SetTimer(Main, -200)
