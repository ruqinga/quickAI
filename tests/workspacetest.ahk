; 第 1 批自测：置顶、历史记录与回收站、自动分类、工作窗口、命令插件。
; 先运行 python tests\api_mock.py 18765；只用本地假引擎。结果写入 workspacetest_result.txt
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

TestStart(A_ScriptDir "\workspacetest_result.txt", "工作窗口、历史记录、回收站、置顶、命令插件（本地假引擎）")
OnError(TestCrash)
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
    Section("数据解析速度", "大文件也能很快读完")
    big := "["
    loop 6000
        big .= (A_Index = 1 ? "" : ",") "{`"k`":`"" Format("{:090}", A_Index) "`"}"
    big .= "]"
    t0 := A_TickCount
    parsed := Json.Parse(big)
    W("   解析 " StrLen(big) " 字用时 " (A_TickCount - t0) " 毫秒")
    Check("解析约 60 万字的数据", "0.8 秒内且内容正确", A_TickCount - t0 < 800 && parsed.Length = 6000 && parsed[6000]["k"] = Format("{:090}", 6000))

    ; ---- 分类规则 ----
    Section("分类规则", "类别从规则文件读取")
    cats := Classifier.Categories()
    Check("读取分类规则", "得到 5 个类别", cats.Length = 5 && cats[1] = "邮件与消息" && cats[5] = "其他")
    got := Classifier.ParseReply("**论文与资料|两篇综述对比**", cats)
    Check("解析分类结果", "取出类别和标题", got && got.category = "论文与资料" && got.title = "两篇综述对比")
    Check("AI 给出列表外的类别", "归入“其他”", Classifier.ParseReply("天气|今天", cats).category = "其他")

    ; ---- 小窗：置顶、保存历史 ----
    c := WebChatWindow(app, action, "【quickAI测试】引用内容", 200, 100)
    Check("聊天窗口打开", "页面加载完成", WaitFor(() => c.ready && c.wv))
    Sleep(500)
    Section("置顶按钮和保存历史", "默认不置顶，回答后存入历史", c)
    Check("新窗口", "默认不置顶", !OnTop(c))
    Js(c, "document.getElementById('pin').click()")
    Check("点图钉", "窗口置顶", WaitFor(() => OnTop(c), 5))
    Check("小窗布局", "不显示两侧栏", Js(c, "getComputedStyle(document.getElementById('side')).display") = '"none"')
    Say(c, "【quickAI测试】第1问")
    Check("回答完成", "对话存入历史", WaitFor(() => History.List().Length = 1))
    id := c.convId
    rec := History.Load(id)
    Check("历史里保存的内容", "原问题、引用内容、实际发送内容", rec["turns"][1]["user"] = "【quickAI测试】第1问" && rec["turns"][1]["context"] = "【quickAI测试】引用内容" && InStr(rec["turns"][1]["sent"], "【quickAI测试】引用内容"))
    Sleep(300)
    Js(c, "document.querySelector('.regen').click()")
    WaitFor(() => !c.busy && Count(c, ".regen") = 1 && !Count(c, "[hidden].answer"))
    Sleep(500)
    Check("重新生成后的历史", "替换而不是多存一条", History.Load(id)["turns"].Length = 1)
    Classifier.Apply(id, {ok: true, text: "邮件与消息|quickAI测试聚餐"})
    Check("应用分类结果", "类别和标题更新", History.Load(id)["category"] = "邮件与消息" && History.Load(id)["title"] = "quickAI测试聚餐")

    ; ---- 展开到工作窗口 ----
    Js(c, "document.getElementById('expand').click()")
    Check("点“展开”", "打开工作窗口并关闭小窗", WaitFor(() => WorkspaceWindow.current && WorkspaceWindow.current.ready && WorkspaceWindow.current.wv && !c.gui))
    Section("展开到工作窗口并续问", "原对话带过来，按类别列在左侧")
    ws := WorkspaceWindow.current
    Section("展开到工作窗口并续问", "原对话带过来，按类别列在左侧", ws)
    Check("展开后的对话", "原对话显示出来", WaitFor(() => Count(ws, ".reply") = 1 && Count(ws, "#history .item") = 1))
    Check("左侧列表", "按类别分组", InStr(Js(ws, "document.querySelector('#history .group').textContent"), "邮件与消息"))
    Say(ws, "【quickAI测试】第2问")
    Check("在工作窗口续问", "追加到同一个对话", WaitFor(() => History.Load(id)["turns"].Length = 2))
    Check("续问时发送的内容", "带上之前的问答", InStr(ws.sess.history[2]["content"], "【quickAI测试】第1问"))

    ; ---- 翻译：直接进回收站 ----
    tr := {title: "quickAI 测试 · 翻译", busyText: "…", prompt: "RULES", imagePrompt: "", args: "", type: "translate"}
    t := WebTranslateWindow(app, tr, "【quickAI测试】待翻译", 200, 100)
    Section("翻译记录和回收站", "翻译直接进回收站，30 天后清除", t)
    Check("翻译对话", "直接进回收站", WaitFor(() => History.List(true).Length = 1) && History.List().Length = 1)
    t.Close()
    tid := History.List(true)[1]["id"]
    History.Restore(tid)
    Check("从回收站恢复", "回到历史列表", History.List().Length = 2)
    History.Trash(tid)

    ; ---- 回收站 30 天 ----
    History.Update(tid, Map("deleted", DateAdd(A_Now, -29, "Days")))
    History.Purge()
    Check("删除 29 天", "仍保留", !!History.Load(tid))
    History.Update(tid, Map("deleted", DateAdd(A_Now, -30, "Days")))
    History.Purge()
    Check("删除满 30 天", "彻底清除", !History.Load(tid))

    ; ---- 工作窗口操作 ----
    Section("历史列表操作", "新建、打开、搜索、改类别、删除都生效", ws)
    Js(ws, "document.getElementById('new-chat').click()")
    Check("点“新对话”", "对话区清空", WaitFor(() => ws.convId = "" && Count(ws, ".reply") = 0))
    Say(ws, "【quickAI测试】第3问")
    Check("新对话提问", "单独存一条", WaitFor(() => History.List().Length = 2 && ws.convId != ""))
    newId := ws.convId
    Sleep(400)
    Js(ws, "document.querySelector('#history .item[data-id=`"" id "`"]').click()")
    Check("点历史条目", "打开那个对话", WaitFor(() => ws.convId = id && Count(ws, ".reply") = 2))
    Js(ws, "search.value='第3问';search.oninput()")
    Check("搜索历史", "只显示匹配项", Count(ws, "#history .item") = 1)
    Js(ws, "search.value='';search.oninput()")
    ws.OnMessage(Map("type", "category", "id", newId, "category", "写作与润色"))
    Classifier.Apply(newId, {ok: true, text: "文件处理|别的"})
    Check("手动改过的类别", "不再被自动分类改掉", History.Load(newId)["category"] = "写作与润色")
    ws.OnMessage(Map("type", "trash", "id", id))
    Check("删除正在看的对话", "进回收站并切到新对话", WaitFor(() => ws.convId = "" && History.List().Length = 1))
    History.Restore(id)
    Sleep(400)
    ws.Load(id)
    Sleep(500)
    Shot(ws, "workspace")
    Js(ws, "document.getElementById('handle').click()")
    Check("点右侧竖条", "资料面板展开", Js(ws, "document.getElementById('panel').offsetWidth > 200") = "true")
    Shot(ws, "panel")
    Js(ws, "document.getElementById('edit-rules').click()")
    Check("打开分类规则", "显示当前规则", WaitFor(() => InStr(Js(ws, "document.getElementById('rules-text').value"), "邮件与消息"), 5))
    Js(ws, "const r=document.getElementById('rules-text');r.value=r.value.replace('- 其他','- 投稿：投稿和审稿\n- 其他');r.oninput();document.getElementById('rules-save').click()")
    Check("保存修改后的规则", "写入用户的规则文件", WaitFor(() => FileExist(Classifier.file) && Classifier.Categories().Length = 6, 5))
    ws.Close()
    Check("关闭工作窗口", "没有残留", !WorkspaceWindow.current)

    ; ---- 命令插件 ----
    Section("命令插件", "同意后运行并显示结果")
    plug := AppConfig.LoadModule(A_ScriptDir "\..\examples\04-word-count")
    Check("读取插件清单", "识别为命令插件", plug.type = "command" && InStr(PluginGate.Command(plug), "run.py"))
    Check("未经同意的插件", "不允许运行", !PluginGate.Allowed(plug))
    PluginGate.Allow(plug)
    Check("同意之后", "允许运行且不再询问", PluginGate.Allowed(plug) && PluginGate.Confirm(plug))
    p := CommandWindow(app, plug, "hello world 你好 （quickAI测试）", 200, 100)
    Check("运行字数统计插件", "结果窗口显示“英文单词：3”", WaitFor(() => p.ready && p.wv && InStr(Js(p, "document.getElementById('result').textContent"), "英文单词：3")))
    Check("插件结果窗口", "没有模型菜单", Count(p, "#engine") = 0)
    p.Close()

    TestEnd()
}
SetTimer(Main, -200)
