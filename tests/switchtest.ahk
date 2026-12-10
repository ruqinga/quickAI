; 窗口内切换引擎自测（真实窗口 + 本地假引擎，不调用任何 AI 服务）。
; 先运行 python tests\api_mock.py 18765，再运行本脚本；结果写入 switchtest_result.txt，窗口截图 switchtest_*.png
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
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk

TestStart(A_ScriptDir "\switchtest_result.txt", "窗口内切换模型、重新生成（本地假引擎，不调用真实 AI）")
OnError(TestCrash)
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
action := {title: "quickAI 测试", busyText: "思考中…", prompt: "", imagePrompt: "", args: "", type: "chat"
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
    Check("聊天窗口打开", "页面加载完成", WaitFor(() => c.ready && c.wv))
    Sleep(500)
    Check("模型菜单内容", "只列出可用的提供商，按提供商分组", Js(c, "[...engine.querySelectorAll('optgroup')].map(g=>g.label).join()") = '"MockA,MockB,Fake,Bad"')
    Check("向接口查询模型", "查到的模型出现在菜单里", WaitFor(() => Js(c, "[...engine.options].some(o=>o.value==='api:MockA|m2-vision')") = "true", 10))
    Check("当前选项的文字", "显示为“提供商 · 模型”", Js(c, "engine.selectedOptions[0].textContent") = '"MockA · a"')
    Section("聊天中途换模型", "换到哪个模型，之前的对话都接得上", c)
    Say(c, "【quickAI测试】第1问")
    Check("第 1 问", "收到回答", WaitFor(() => c.memory.turns.Length = 1))
    Pick(c, "agent:Fake")
    Check("切换到另一个提供商", "本窗口改用新提供商", WaitFor(() => c.app.cfg.provider = "agent:Fake"))
    Check("切换的影响范围", "默认引擎不变", app.cfg.provider = "api:MockA")
    Say(c, "【quickAI测试】第2问")
    Check("回答生成中", "模型菜单变灰", Js(c, "engine.disabled") = "true")
    c.SwitchEngine("api:MockB")
    Check("生成中强行切换", "不切换", c.app.cfg.provider = "agent:Fake")
    Check("第 2 问", "收到回答", WaitFor(() => c.memory.turns.Length = 2))
    sent := c.sess.turns[1][1]
    Check("换模型后接着聊", "新模型收到之前的问答和新问题", InStr(sent, "【quickAI测试】第1问") && InStr(sent, "第1轮") && InStr(sent, "【quickAI测试】第2问"))
    Check("保存的问题", "是原问题，不含拼接的历史", c.memory.turns[2].ask = "【quickAI测试】第2问")
    Say(c, "【quickAI测试】第3问")
    Check("第 3 问", "收到回答", WaitFor(() => c.memory.turns.Length = 3))
    Check("不换模型时", "不重复发送历史", !InStr(c.sess.turns[2][1], "对话记录"))
    Pick(c, "api:MockB")
    WaitFor(() => c.app.cfg.provider = "api:MockB")
    Say(c, "【quickAI测试】第4问")
    Check("第 4 问", "收到回答", WaitFor(() => c.memory.turns.Length = 4))
    sent := c.sess.history[2]["content"]
    Check("再换到接口模型", "收到全部之前的问答", InStr(sent, "【quickAI测试】第1问") && InStr(sent, "【quickAI测试】第2问") && InStr(sent, "【quickAI测试】第3问") && InStr(sent, "【quickAI测试】第4问"))
    Section("回答下方的重新生成", "成功则替换原回答，失败则保留原回答", c)
    Check("菜单位置", "在输入框右下角", Js(c, "!!engine.closest('.composer')") = "true")
    Check("重新生成按钮", "只有最后一条回答下面有", Count(c, ".regen") = 1)
    Pick(c, "agent:Fake")
    WaitFor(() => c.app.cfg.provider = "agent:Fake")
    Regen(c)
    Check("换模型后重新生成", "由新模型给出回答", WaitFor(() => !c.busy && c.memory.turns.Length = 4 && InStr(c.memory.turns[4].reply, "第二段")))
    Sleep(300)
    sent := c.sess.turns[1][1]
    Check("重新生成发送的内容", "同一问题只发一次", InStr(sent, "【quickAI测试】第3问") && StrSplit(sent, "【quickAI测试】第4问").Length = 2)
    Check("重新生成成功", "新回答替换旧回答", Count(c, ".answer") = 4 && Count(c, ".regen") = 1)
    Pick(c, "api:Bad")
    WaitFor(() => c.app.cfg.provider = "api:Bad")
    kept := c.memory.turns[4].reply
    Regen(c)
    Check("用错误的 Key 重新生成", "显示错误信息", WaitFor(() => Count(c, ".regen-error") = 1 && !c.busy))
    Sleep(300)
    Check("重新生成失败后", "保留原回答", c.memory.turns.Length = 4 && c.memory.turns[4].reply = kept && Count(c, ".answer:not([hidden])") = 4 && Count(c, ".regen-error") = 1)
    Pick(c, "api:MockB")
    WaitFor(() => c.app.cfg.provider = "api:MockB")
    Say(c, "【quickAI测试】第5问")
    Check("失败后继续提问", "正常回答", WaitFor(() => c.memory.turns.Length = 5))
    Sleep(300)
    Check("失败后的上下文", "之前的问答仍完整", InStr(c.sess.history[2]["content"], "【quickAI测试】第4问"))
    Check("按钮位置更新", "移到最新回答下面", Count(c, ".regen") = 1 && Count(c, ".regen-error") = 0)
    Shot(c, "chat")
    c.Close()

    ; ---- 历史里的截图：能看图的收原图，不能看图的换成文字 ----
    Section("历史里的截图", "能看图的发原图，不能看图的发文字")
    m := ChatMemory()
    img := Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", "AAAA"))
    m.Add([img, Map("type", "text", "text", "看图")], "好的")
    m.Switched()
    v := m.Wrap("继续", true), t := m.Wrap("继续", false)
    Check("历史截图发给能看图的模型", "发送原图", v is Array && v.Length = 3 && v[2]["type"] = "image")
    Check("历史截图发给不能看图的模型", "换成文字说明", t is String && InStr(t, "截图") && InStr(t, "继续"))

    ; ---- 模型选择只改本窗口 ----
    x := WebResultWindow(app, action, "X", 200, 100)
    WaitFor(() => x.ready && x.wv && !x.sess)
    Section("只改本窗口的模型", "默认设置不受影响", x)
    x.SetModel("api:MockA", "m2-vision")
    Check("改接口模型", "只影响本窗口", x.app.cfg.Engine("api:MockA").model = "m2-vision" && app.cfg.Engine("api:MockA").model = "a")
    x.action := {args: "--model haiku", title: ""}
    x.SetModel("claude", "opus")
    Check("改 Claude 模型", "覆盖模块里指定的模型", x.ModelOf("claude") = "opus" && !InStr(x.app.cfg.extraArgs, "sonnet") && InStr(app.cfg.extraArgs, "sonnet"))
    x.SetModel("codex", "gpt-test")
    Check("改 Codex 模型", "只影响本窗口", x.ModelOf("codex") = "gpt-test" && app.cfg.codexModel = "")
    t0 := A_TickCount
    found := WebAiWindow.CodexModels()
    names := ""
    for f in found
        names .= f[1] " "
    W("codex models: " found.Length " read in " (A_TickCount - t0) " ms: " names)
    x.Close()

    ; ---- 结果窗口：切换即重新生成 ----
    r := WebResultWindow(app, action, "【quickAI测试】待处理的原文", 200, 100)
    Check("结果窗口打开", "生成出结果", WaitFor(() => r.ready && r.wv && !r.sess))
    Section("结果窗口换模型", "立即用新模型重新生成", r)
    n := r.app.sessions.Length
    Pick(r, "agent:Fake")
    Check("结果窗口里换模型", "立即重新生成", WaitFor(() => r.app.sessions.Length = n + 1 && !r.sess))
    Check("新结果内容", "显示新模型的输出", InStr(Js(r, "document.getElementById('result').textContent"), "第二段"))
    Shot(r, "result")
    r.Close()

    ; ---- 翻译窗口 ----
    tr := {title: "quickAI 测试 · 翻译", busyText: "翻译中…", prompt: "【quickAI测试】翻译规则", imagePrompt: "", args: "", type: "translate"}
    t := WebTranslateWindow(app, tr, "【quickAI测试】第1句待翻译", 200, 100)
    Section("翻译窗口换模型和重新生成", "规则带过去，每句只留一份译文", t)
    Check("翻译选中的文字", "收到译文", WaitFor(() => t.ready && t.memory.turns.Length = 1))
    Pick(t, "agent:Fake")
    WaitFor(() => t.app.cfg.provider = "agent:Fake")
    Say(t, "【quickAI测试】第2句待翻译")
    Check("换模型后再翻译一句", "收到译文", WaitFor(() => t.memory.turns.Length = 2))
    sent := t.sess.turns[1][1]
    Check("换模型后的翻译规则", "规则和历史一起带过去", InStr(sent, "【quickAI测试】翻译规则") && InStr(sent, "【quickAI测试】第1句待翻译") && InStr(sent, "【quickAI测试】第2句待翻译"))
    Check("回答完成后", "模型菜单恢复可用", WaitFor(() => Js(t, "engine.disabled") = "false", 5))
    n := t.app.sessions.Length
    Regen(t)
    Check("翻译重新生成", "完成且没有残留的隐藏内容", WaitFor(() => t.app.sessions.Length > n && !t.busy && Count(t, ".regen") = 1 && !Count(t, "#log [hidden]")))
    Check("重新生成后的译文", "每句只有一份", Count(t, ".turn") = 2 && Count(t, ".tr") = 2 && t.memory.turns.Length = 2)
    Pick(t, "api:Bad")
    WaitFor(() => t.app.cfg.provider = "api:Bad")
    Regen(t)
    Check("翻译重新生成失败", "显示错误信息", WaitFor(() => Count(t, ".regen-error") = 1 && !t.busy))
    Check("失败后的译文", "换回原译文", t.memory.turns.Length = 2 && Count(t, ".tr") = 2 && Count(t, ".regen") = 1)
    Shot(t, "translate")
    t.Close()

    TestEnd()
}
SetTimer(Main, -200)
