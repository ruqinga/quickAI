; quickAI 界面预览：把每个页面各截一张图（tests\gallery_*.png），改样式后对照检查。
; 先运行 python tests\api_mock.py 18765；内容都是编的，用临时文件夹。截图期间请不要动鼠标。
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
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
#Include ..\lib\SlideMenu.ahk
#Include ..\lib\RadialMenu.ahk
#Include ..\lib\Snippets.ahk
#Include ..\lib\SettingsWindow.ahk
#Include ..\features\library\library.ahk
#Include ..\features\plugins\plugins.ahk

TestStart(A_ScriptDir "\gallery_result.txt", "界面预览截图")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -150000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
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
    chat := WebChatWindow(app, Action("chat"), "周五下午三点开会。", 500, 100)
    Ready(chat)
    Js(chat, "(()=>{const t=document.querySelector('textarea');t.value='那天说吃饭是几点？';t.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}))})()")
    Sleep(300), Idle(chat), Snap(chat, "chat"), chat.Close()

    tr := WebTranslateWindow(app, Action("translate"), "The meeting is on Friday afternoon.", 500, 100)
    Ready(tr), Idle(tr), Snap(tr, "translate"), tr.Close()

    one := AppConfig.MakeAction(Map("Name", "润色", "Type", "oneshot", "Title", "润色英文"), "x", box, "{text}")
    res := WebResultWindow(app, one, "He go to school.", 500, 100)
    Ready(res), Idle(res), Snap(res, "result"), res.Close()

    dic := WebTranslateWindow.Open(app, Action("translate"), "memory", 500, 100)
    Ready(dic, 2500), Snap(dic, "dictionary"), dic.Close()

    ws := WorkspaceWindow.Open(app)
    if !IsObject(ws)
        ws := WorkspaceWindow.current
    Ready(ws, 1500), Snap(ws, "workspace"), ws.Close()

    ws := WorkspaceWindow.Open(app, "", "library")
    Ready(ws, 1500), Snap(ws, "library")
    ws.ShowPage("plugins"), Sleep(800), Snap(ws, "plugins")
    ws.Close()

    set := SettingsWindow.Open(app)
    Ready(set, 1500), Snap(set, "settings")
    set.Close()

    fresh := {title: "周末聚餐", summary: "- 周日晚上七点聚餐`n- 地点在老地方", tags: [], keywords: [], related: []
        , question: "你上次记的是周六晚上七点聚餐，这次说改到周日，要改成周日吗？"}
    ask := ConfirmWindow(app, Library.All()[1], fresh, {text: "聚餐改到周日了", source: "Weixin", b64: ""})
    Ready(ask), Snap(ask, "confirm"), ask.decided := true, ask.Close()

    png := "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR4nGPQyHuGFTEMLQkA72RfATlaKPcAAAAASUVORK5CYII="
    mo := MosaicWindow({b64: png, w: 360, h: 160}, 500, 100, (*) => 0, "记到备忘录")
    Ready(mo), Snap(mo, "mosaic"), mo.Close()
    TestEnd()
}
SetTimer(Main, -200)
