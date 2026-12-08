; 第 1 批自测：置顶、历史记录与回收站、自动分类、工作窗口、命令插件。
; 先运行 python tests\api_mock.py 18765；只用本地假引擎。结果写入 workspacetest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\Workspace.ahk
#Include ..\lib\Plugins.ahk

global out := A_ScriptDir "\workspacetest_result.txt", fails := 0
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
Check(name, ok) {
    global fails
    fails += ok ? 0 : 1
    W((ok ? "PASS " : "FAIL ") name)
}
OnError((e, m) => (W("ERR " e.Message " " e.Extra " " e.File " line " e.Line), ExitApp(1), 1))
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -120000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\workspacetest"
try DirDelete(box, true)
DirCreate(box)
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
PluginGate.file := box "\allowed.txt"

; 分类也走假接口：mock 回显提示词开头，这里让规则第一行本身就是“类别|标题”之外的内容
ini := box "\a.ini"
FileAppend("[General]`nProvider=api:Mock`nTimeoutSec=30`nAutoClassify=0`n"
    . "[Api.Mock]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`n", ini, "UTF-8")

class StubApp {
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["api:Mock"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    ShowSettings() => 0
    NewSession(a, id := "") => ApiSession(this.cfg.Engine(this.cfg.provider))
}
app := StubApp(AppConfig(ini))
app.cfg.actions := []
action := {title: "Chat with AI", busyText: "…", prompt: "", imagePrompt: "", args: "", type: "chat"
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
OnTop(win) => !!(WinGetExStyle("ahk_id " win.gui.Hwnd) & 0x8)
Shot(win, name) {
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(600)
    WinGetPos(&x, &y, &w, &h, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, w, h)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
    bin := Buffer(n)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
    f := FileOpen(A_ScriptDir "\workspacetest_" name ".png", "w"), f.RawWrite(bin), f.Close()
}

Main() {
    ; ---- JSON 解析速度（之前 600 KB 要几秒）----
    big := "["
    loop 6000
        big .= (A_Index = 1 ? "" : ",") "{`"k`":`"" Format("{:090}", A_Index) "`"}"
    big .= "]"
    t0 := A_TickCount
    parsed := Json.Parse(big)
    W("json " StrLen(big) " chars in " (A_TickCount - t0) " ms")
    Check("json parse is fast and correct", A_TickCount - t0 < 800 && parsed.Length = 6000 && parsed[6000]["k"] = Format("{:090}", 6000))

    ; ---- 分类规则 ----
    cats := Classifier.Categories()
    Check("categories read from rules", cats.Length = 5 && cats[1] = "邮件与消息" && cats[5] = "其他")
    got := Classifier.ParseReply("**论文与资料|两篇综述对比**", cats)
    Check("classify reply parsed", got && got.category = "论文与资料" && got.title = "两篇综述对比")
    Check("unknown category goes to 其他", Classifier.ParseReply("天气|今天", cats).category = "其他")

    ; ---- 小窗：置顶、保存历史 ----
    c := WebChatWindow(app, action, "QUOTED-TEXT", 200, 100)
    Check("chat ready", WaitFor(() => c.ready && c.wv))
    Sleep(500)
    Check("not on top by default", !OnTop(c))
    Js(c, "document.getElementById('pin').click()")
    Check("pin puts window on top", WaitFor(() => OnTop(c), 5))
    Check("small window hides side bars", Js(c, "getComputedStyle(document.getElementById('side')).display") = '"none"')
    Say(c, "FIRST-QUESTION")
    Check("saved to history", WaitFor(() => History.List().Length = 1))
    id := c.convId
    rec := History.Load(id)
    Check("stores what was shown and sent", rec["turns"][1]["user"] = "FIRST-QUESTION" && rec["turns"][1]["context"] = "QUOTED-TEXT" && InStr(rec["turns"][1]["sent"], "QUOTED-TEXT"))
    Sleep(300)
    Js(c, "document.querySelector('.regen').click()")
    WaitFor(() => !c.busy && Count(c, ".regen") = 1 && !Count(c, "[hidden].answer"))
    Sleep(500)
    Check("regenerate replaces stored turn", History.Load(id)["turns"].Length = 1)
    Classifier.Apply(id, {ok: true, text: "邮件与消息|聚餐时间"})
    Check("classification applied", History.Load(id)["category"] = "邮件与消息" && History.Load(id)["title"] = "聚餐时间")

    ; ---- 展开到工作窗口 ----
    Js(c, "document.getElementById('expand').click()")
    Check("expand opens workspace", WaitFor(() => WorkspaceWindow.current && WorkspaceWindow.current.ready && WorkspaceWindow.current.wv && !c.gui))
    ws := WorkspaceWindow.current
    Check("conversation carried over", WaitFor(() => Count(ws, ".reply") = 1 && Count(ws, "#history .item") = 1))
    Check("grouped by category", InStr(Js(ws, "document.querySelector('#history .group').textContent"), "邮件与消息"))
    Say(ws, "SECOND-QUESTION")
    Check("continue in workspace", WaitFor(() => History.Load(id)["turns"].Length = 2))
    Check("new engine session got history", InStr(ws.sess.history[2]["content"], "FIRST-QUESTION"))

    ; ---- 翻译：直接进回收站 ----
    tr := {title: "翻译", busyText: "…", prompt: "RULES", imagePrompt: "", args: "", type: "translate"}
    t := WebTranslateWindow(app, tr, "TRANSLATE-ME", 200, 100)
    Check("translation goes to recycle bin", WaitFor(() => History.List(true).Length = 1) && History.List().Length = 1)
    t.Close()
    tid := History.List(true)[1]["id"]
    History.Restore(tid)
    Check("restore from bin", History.List().Length = 2)
    History.Trash(tid)

    ; ---- 回收站 30 天 ----
    History.Update(tid, Map("deleted", DateAdd(A_Now, -29, "Days")))
    History.Purge()
    Check("kept for 29 days", !!History.Load(tid))
    History.Update(tid, Map("deleted", DateAdd(A_Now, -30, "Days")))
    History.Purge()
    Check("purged after 30 days", !History.Load(tid))

    ; ---- 工作窗口操作 ----
    Js(ws, "document.getElementById('new-chat').click()")
    Check("new conversation", WaitFor(() => ws.convId = "" && Count(ws, ".reply") = 0))
    Say(ws, "THIRD-QUESTION")
    Check("second conversation saved", WaitFor(() => History.List().Length = 2 && ws.convId != ""))
    newId := ws.convId
    Sleep(400)
    Js(ws, "document.querySelector('#history .item[data-id=`"" id "`"]').click()")
    Check("open from list", WaitFor(() => ws.convId = id && Count(ws, ".reply") = 2))
    Js(ws, "search.value='THIRD';search.oninput()")
    Check("search filters list", Count(ws, "#history .item") = 1)
    Js(ws, "search.value='';search.oninput()")
    ws.OnMessage(Map("type", "category", "id", newId, "category", "写作与润色"))
    Classifier.Apply(newId, {ok: true, text: "文件处理|别的"})
    Check("manual category is kept", History.Load(newId)["category"] = "写作与润色")
    ws.OnMessage(Map("type", "trash", "id", id))
    Check("deleting current conversation starts a new one", WaitFor(() => ws.convId = "" && History.List().Length = 1))
    History.Restore(id)
    Sleep(400)
    ws.Load(id)
    Sleep(500)
    Shot(ws, "workspace")
    Js(ws, "document.getElementById('handle').click()")
    Check("side panel expands", Js(ws, "document.getElementById('panel').offsetWidth > 200") = "true")
    Shot(ws, "panel")
    Js(ws, "document.getElementById('edit-rules').click()")
    Check("rules dialog shows rules", WaitFor(() => InStr(Js(ws, "document.getElementById('rules-text').value"), "邮件与消息"), 5))
    Js(ws, "const r=document.getElementById('rules-text');r.value=r.value.replace('- 其他','- 投稿：投稿和审稿\n- 其他');r.oninput();document.getElementById('rules-save').click()")
    Check("rules saved to user file", WaitFor(() => FileExist(Classifier.file) && Classifier.Categories().Length = 6, 5))
    ws.Close()
    Check("workspace closed cleanly", !WorkspaceWindow.current)

    ; ---- 命令插件 ----
    plug := AppConfig.LoadModule(A_ScriptDir "\..\examples\04-word-count")
    Check("plugin manifest read", plug.type = "command" && InStr(PluginGate.Command(plug), "run.py"))
    Check("not allowed before asking", !PluginGate.Allowed(plug))
    PluginGate.Allow(plug)
    Check("allowed after consent", PluginGate.Allowed(plug) && PluginGate.Confirm(plug))
    p := CommandWindow(app, plug, "hello world 你好", 200, 100)
    Check("plugin output shown", WaitFor(() => p.ready && p.wv && InStr(Js(p, "document.getElementById('result').textContent"), "英文单词：2")))
    Check("no model menu for plugins", Count(p, "#engine") = 0)
    p.Close()

    W("failures: " fails)
    ExitApp(fails ? 1 : 0)
}
SetTimer(Main, -200)
