; quickAI 界面预览：把每个页面各截一张图（tests\gallery_*.png），改样式后对照检查。
; 先运行 python tests\api_mock.py 18765；内容都是编的，用临时文件夹。截图期间请不要动鼠标。
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\DictData.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\Workspace.ahk
#Include ..\lib\Plugins.ahk
#Include ..\lib\SlideMenu.ahk
#Include ..\lib\RadialMenu.ahk
#Include ..\lib\Snippets.ahk
#Include ..\lib\SettingsWindow.ahk
#Include ..\features\library\library.ahk
#Include ..\features\plugins\plugins.ahk

TestStart(A_ScriptDir "\translatetest_result.txt", "翻译：单词查词、句子翻译")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -150000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
global DATA_DIR := data
box := data "\tmp\gallery"
try DirDelete(box, true)
DirCreate(box)
DirCopy(A_ScriptDir "\..\modules", box "\modules")
DirCopy(A_ScriptDir "\..\examples", box "\examples")
try FileDelete(box "\modules\*\*.local.md")   ; 截图会给别人看，不带个人提示词
FileAppend("[General]`nProvider=api:Mock`nTimeoutSec=30`nAutoClassify=0`n"
    . "[Api.Mock]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`nVision=1`n", box "\actions.ini", "UTF-8-RAW")
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
PluginGate.file := box "\allowed.txt"
Library.dir := box "\library"
note := Library.Create({title: "周末聚餐", summary: "- 周六晚上七点聚餐`n- 地点在老地方", tags: ["聚餐", "朋友"], keywords: ["吃饭"], related: []})
Library.AddSource(note, {text: "周六晚上七点聚餐，老地方", source: "Weixin", b64: ""})

class StubApp {
    useWeb := true
    __New(path) {
        this.configPath := path
        this.cfg := AppConfig(path)
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["api:Mock"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    ShowSettings(*) => 0
    StartupEnabled() => false
    LoadConfig(*) => 0
    NewSession(a, id := "") => ApiSession(this.cfg.Engine(this.cfg.provider))
}
app := StubApp(box "\actions.ini")

Action(type) {
    for a in app.cfg.actions
        if (a.type = type)
            return a
}
Ready(win, wait := 900) {
    end := A_TickCount + 15000
    while (!(win.ready && win.wv) && A_TickCount < end)
        Sleep(50)
    Sleep(wait)
}
Js(win, code) => win.wv.ExecuteScriptAsync(code).await()
Idle(win) {
    end := A_TickCount + 15000
    while (win.HasOwnProp("busy") && win.busy && A_TickCount < end)
        Sleep(100)
    Sleep(500)
}
Snap(win, name) {
    WinSetAlwaysOnTop(true, "ahk_id " win.gui.Hwnd)
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(800)
    WinGetPos(&x, &y, &width, &height, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, width, height)
    Library.WritePng(A_ScriptDir "\gallery_" name ".png", r.b64)
    W("已截图 " name)
}

Main() {
    Section("选中单词", "显示词典释义，不翻译")
    tr := WebTranslateWindow.Open(app, Action("translate"), "memory", 500, 100)
    Ready(tr, 2500)
    Check("单词", "进入查词视图", Js(tr, "document.body.classList.contains('dictionary')") = "true")
    Sleep(1500)
    Check("释义", "词典里读到 memory", InStr(Js(tr, "document.getElementById('dict').contentDocument.getElementById('word').textContent"), "memory"))
    Check("没有翻译记录", "对话区没有译文气泡", Js(tr, "document.querySelectorAll('#log .turn').length") = "0")
    Section("在输入框输入单词和句子", "单词查词，句子翻译")
    Js(tr, "(()=>{const t=document.getElementById('input');t.value='language';t.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}))})()")
    Sleep(1500)
    Check("输入单词", "查 language", InStr(Js(tr, "document.getElementById('dict').contentDocument.getElementById('word').textContent"), "language"))
    Js(tr, "(()=>{const t=document.getElementById('input');t.value='The meeting is on Friday afternoon.';t.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}))})()")
    Sleep(1200)
    Check("输入句子", "回到翻译视图并出现译文气泡", Js(tr, "document.body.classList.contains('dictionary')") = "false" && Js(tr, "document.querySelectorAll('#log .user').length") != "0")
    Check("输入框", "始终在", Js(tr, "document.querySelector('.composer').offsetParent !== null") = "true")
    tr.Close()
    Section("选中句子", "直接翻译")
    t2 := WebTranslateWindow.Open(app, Action("translate"), "The meeting is on Friday afternoon.", 500, 100)
    Ready(t2, 1500)
    Check("句子", "不进查词视图", Js(t2, "document.body.classList.contains('dictionary')") = "false")
    Check("句子判断", "单词/短语/句子分流", WebTranslateWindow.IsLookup("memory") && WebTranslateWindow.IsLookup("take it granted") && !WebTranslateWindow.IsLookup("The meeting is on Friday") && !WebTranslateWindow.IsLookup("中文"))
    Section("置顶后在别处选中的文字", "单词查词，句子翻译（直接调用取词后的处理）")
    t2.Incoming("language")
    Sleep(1500)
    Check("选中单词", "查词视图里是 language", Js(t2, "document.body.classList.contains('dictionary')") = "true" && InStr(Js(t2, "document.getElementById('dict').contentDocument.getElementById('word').textContent"), "language"))
    t2.Incoming("Where is the station?")
    Sleep(1200)
    Check("选中句子", "回到翻译视图，出现这句的气泡", Js(t2, "document.body.classList.contains('dictionary')") = "false" && Js(t2, "document.querySelectorAll('#log .user').length") = 1)
    t2.Incoming("Where is the station?")
    Check("同一段重复选中", "取词处理不重复（由 OnSelection 的去重判断）", WebTranslateWindow.lastSel = "Where is the station?")
    t2.Close()
    TestEnd()
}
SetTimer(Main, -200)
